function Test-MPAIGOV1074 {
    <#
    .SYNOPSIS
    Finds agent identity blueprint owners who aren't protected like privileged accounts.
    .DESCRIPTION
    Owners of a blueprint or blueprint principal can create and change its agent identities without holding an
    Agent ID role, so their accounts should be protected like administrator accounts. Reads the owners of every
    agent identity blueprint and blueprint principal (v1.0), then each owner's accountEnabled and userType, and
    reports/authenticationMethods/userRegistrationDetails/{id} for the registered methods.

    A user owner fails when the account is disabled, is a guest, or has no phishing-resistant method registered
    (FIDO2 security key, passkey, Windows Hello for Business or macOS Secure Enclave key). This is registration,
    not enforcement: it doesn't show that Conditional Access requires the method. Certificate-based
    authentication isn't read from this report, so an owner who uses only a certificate is reported.
    Owners that aren't users (for example service principals) are listed for review but don't fail the test.
    .EXAMPLE
    Test-MPAIGOV1074
    .LINK
    https://learn.microsoft.com/graph/api/agentidentityblueprint-list-owners?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/api/resources/userregistrationdetails?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1074',
        Title        = 'Agent identity blueprint owners should be protected like privileged accounts',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Application',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6(5)',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:User.Read.All', 'Graph:Application:AuditLog.Read.All', 'Graph:Application:AgentIdentityBlueprint.Read.All', 'Graph:Application:AgentIdentityBlueprintPrincipal.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $Objects = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'applications/microsoft.graph.agentIdentityBlueprint' -Select @('id', 'displayName') |
                Where-Object { $_ -and $_.id } | Select-Object @{ n = 'Name'; e = { [string]$_.displayName } },
                    @{ n = 'Uri'; e = { "applications/$($_.id)/microsoft.graph.agentIdentityBlueprint/owners" } }
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal' -Select @('id', 'displayName') |
                Where-Object { $_ -and $_.id } | Select-Object @{ n = 'Name'; e = { "$($_.displayName) (principal)" } },
                    @{ n = 'Uri'; e = { "servicePrincipals/$($_.id)/microsoft.graph.agentIdentityBlueprintPrincipal/owners" } }
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identity blueprints (403). Confirm the AgentIdentityBlueprint.Read.All, AgentIdentityBlueprintPrincipal.Read.All and Application.Read.All permissions before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Owned = @{}
    $Types = @{}
    foreach ($Object in $Objects) {
        try {
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri $Object.Uri | Where-Object { $_ -and $_.id } | ForEach-Object {
                $Id = [string]$_.id
                $Owned[$Id] = @(@($Owned[$Id]) + $Object.Name | Where-Object { $_ })
                $Types[$Id] = [string]$_.'@odata.type'
            }
        } catch {
            Write-Verbose "Couldn't read owners of $($Object.Name): $($_.Exception.Message)"
            $Unread.Add("owners of $($Object.Name)")
        }
    }

    $PhishingResistant = 'fido2SecurityKey', 'passKeyDeviceBound', 'passKeyDeviceBoundAuthenticator', 'passKeyDeviceBoundWindowsHello', 'passKeySynced', 'windowsHelloForBusiness', 'macOsSecureEnclaveKey'
    $UserIds = @($Owned.Keys | Where-Object { $Types[$_] -eq '#microsoft.graph.user' })
    $OtherCount = $Owned.Count - $UserIds.Count

    $Findings = @(
        foreach ($Id in $UserIds) {
            try {
                $User = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "users/$Id" -Select @('id', 'userPrincipalName', 'accountEnabled', 'userType')
            } catch {
                Write-Verbose "Couldn't read owner $Id`: $($_.Exception.Message)"
                $Unread.Add("owner $Id")
                continue
            }
            $Issues = @(
                if ([string]$User.accountEnabled -eq 'false') { 'disabled account' }
                if ([string]$User.userType -eq 'Guest') { 'guest' }
                try {
                    $Registration = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "reports/authenticationMethods/userRegistrationDetails/$Id"
                    if (@($Registration.methodsRegistered | Where-Object { $_ -in $PhishingResistant }).Count -eq 0) { 'no phishing-resistant method registered' }
                } catch {
                    Write-Verbose "Couldn't read registration details for $Id`: $($_.Exception.Message)"
                    $Unread.Add("authentication methods of $($User.userPrincipalName)")
                }
            )
            if ($Issues.Count -gt 0) {
                $User | Select-Object @{ n = 'Owner'; e = { [string]$_.userPrincipalName } },
                    @{ n = 'Owns'; e = { $Owned[$Id] -join ', ' } }, @{ n = 'Issues'; e = { $Issues -join '; ' } }
            }
        }
    )

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }
    $OtherText = if ($OtherCount -gt 0) { "`n`n$OtherCount owner(s) aren't users (for example service principals). Review them separately." } else { '' }

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) blueprint owner(s) who aren't protected like privileged accounts."
            $Findings | Sort-Object Owner | ConvertTo-AIGovMarkdownTable -Property 'Owner', 'Owns', 'Issues'
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $OtherText + $UnreadText) -Severity 'High'
        return $false
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read is a finding, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. All $($UserIds.Count) user owner(s) of agent identity blueprints and blueprint principals are enabled members with a phishing-resistant method registered.$OtherText"
    return $true
}
