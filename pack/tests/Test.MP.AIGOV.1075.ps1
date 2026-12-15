function Test-MPAIGOV1075 {
    <#
    .SYNOPSIS
    Finds agent identity blueprint federated credentials that aren't on your approved list.
    .DESCRIPTION
    A federated identity credential lets an outside token (issuer and subject) sign in as the blueprint, and so as
    its agents. Reads every agent identity blueprint and its federatedIdentityCredentials (v1.0).

    A credential fails when "issuer|subject" doesn't match an entry in AIGOV.ApprovedBlueprintFederatedCredentials
    (wildcards allowed), or when an audience doesn't start with api://AzureADTokenExchange. A credential with no
    subject (one that uses a claims matching expression) is compared as "issuer|".

    With no approved list the test skips and prints the current values so you can review them and paste the ones
    you approve.
    .EXAMPLE
    Test-MPAIGOV1075
    .LINK
    https://learn.microsoft.com/graph/api/federatedidentitycredential-list?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/entra/workload-id/workload-identity-federation
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1075',
        Title        = 'Agent identity blueprint federated credentials should match approved workloads',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Application',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:IA-5',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:AgentIdentityBlueprint.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.IdentityOwnership',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedBlueprintFederatedCredentials')]
        [string[]]$ApprovedCredentials = @()
    )

    try {
        $Blueprints = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'applications/microsoft.graph.agentIdentityBlueprint' -Select @('id', 'displayName', 'appId') | Where-Object { $_ -and $_.id })
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identity blueprints (403). Confirm the AgentIdentityBlueprint.Read.All and Application.Read.All permissions before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Credentials = @(
        foreach ($Blueprint in $Blueprints) {
            try {
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "applications/$($Blueprint.id)/federatedIdentityCredentials" |
                    Where-Object { $_ } | Select-Object @{ n = 'Blueprint'; e = { [string]$Blueprint.displayName } },
                        @{ n = 'Credential'; e = { [string]$_.name } }, @{ n = 'Issuer'; e = { [string]$_.issuer } },
                        @{ n = 'Subject'; e = { [string]$_.subject } }, @{ n = 'Audiences'; e = { @($_.audiences) -join ', ' } }
            } catch {
                Write-Verbose "Couldn't read federated credentials of $($Blueprint.id): $($_.Exception.Message)"
                $Unread.Add("federated credentials of $($Blueprint.displayName)")
            }
        }
    )

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }
    $Approved = @($ApprovedCredentials | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($Credentials.Count -gt 0 -and $Approved.Count -eq 0) {
        $Table = $Credentials | Sort-Object Blueprint, Credential | ConvertTo-AIGovMarkdownTable -Property 'Blueprint', 'Credential', 'Issuer', 'Subject', 'Audiences'
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No approved list is set. Review the federated credentials, then add each approved one to AIGOV.ApprovedBlueprintFederatedCredentials as issuer|subject.'
        ) -Result ("$($Credentials.Count) federated credential(s) on agent identity blueprints:`n`n$Table" + $UnreadText)
        return $null
    }

    $Findings = @(
        $Credentials | Where-Object {
            -not (Test-AIGovApproved -Value "$($_.Issuer)|$($_.Subject)" -Approved $Approved) -or
            @($_.Audiences -split ', ' | Where-Object { $_ -notlike 'api://AzureADTokenExchange*' }).Count -gt 0
        }
    )

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) of $($Credentials.Count) federated credential(s) that aren't approved or use an unexpected audience."
            $Findings | Sort-Object Blueprint, Credential | ConvertTo-AIGovMarkdownTable -Property 'Blueprint', 'Credential', 'Issuer', 'Subject', 'Audiences'
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $UnreadText) -Severity 'High'
        return $false
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read is a finding, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. All $($Credentials.Count) federated credential(s) on $($Blueprints.Count) agent identity blueprint(s) are approved."
    return $true
}
