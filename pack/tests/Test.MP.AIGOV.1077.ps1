function Test-MPAIGOV1077 {
    <#
    .SYNOPSIS
    Finds high-impact delegated scopes listed as inheritable on agent identity blueprints.
    .DESCRIPTION
    Reads each blueprint's inheritablePermissions (v1.0). For entries that list scopes (kind enumerated), a scope
    fails when Test-AIGovHighImpactScope treats it as high impact and it doesn't match an entry in
    AIGOV.ApprovedInheritableScopes.

    Entries that inherit every scope (kind allAllowed) are MT.1211 and aren't reported here. A scope is only
    inherited when it is also granted to the blueprint principal; this test reports the configuration.
    .EXAMPLE
    Test-MPAIGOV1077
    .LINK
    https://learn.microsoft.com/graph/api/agentidentityblueprint-list-inheritablepermissions?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/entra/agent-id/concept-inheritable-permissions
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1077',
        Title        = 'Agent identity blueprints should not list high-impact inheritable scopes',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Application',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:AgentIdentityBlueprint.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedInheritableScopes')]
        [string[]]$ApprovedScopes = @()
    )

    try {
        $Blueprints = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'applications/microsoft.graph.agentIdentityBlueprint' -Select @('id', 'displayName') | Where-Object { $_ -and $_.id })
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identity blueprints (403). Confirm the AgentIdentityBlueprint.Read.All permission before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Findings = @(
        foreach ($Blueprint in $Blueprints) {
            try {
                $Entries = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "applications/$($Blueprint.id)/microsoft.graph.agentIdentityBlueprint/inheritablePermissions" | Where-Object { $_ })
            } catch {
                Write-Verbose "Couldn't read inheritable permissions of $($Blueprint.id): $($_.Exception.Message)"
                $Unread.Add("inheritable permissions of $($Blueprint.displayName)")
                continue
            }
            foreach ($Entry in @($Entries | Where-Object { [string]$_.inheritableScopes.kind -eq 'enumerated' })) {
                $High = @($Entry.inheritableScopes.scopes | Where-Object {
                        $_ -and (Test-AIGovHighImpactScope -Name $_) -and -not (Test-AIGovApproved -Value $_ -Approved $ApprovedScopes)
                    })
                if ($High.Count -gt 0) {
                    $Blueprint | Select-Object @{ n = 'Blueprint'; e = { [string]$_.displayName } },
                        @{ n = 'Resource app ID'; e = { [string]$Entry.resourceAppId } }, @{ n = 'Scopes'; e = { $High -join ', ' } }
                }
            }
        }
    )

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) blueprint permission entry(ies) listing high-impact inheritable scopes."
            $Findings | Sort-Object Blueprint | ConvertTo-AIGovMarkdownTable -Property 'Blueprint', 'Resource app ID', 'Scopes'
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

    Add-MtTestResultDetail -Result "Well done. None of the $($Blueprints.Count) agent identity blueprint(s) lists an unapproved high-impact inheritable scope."
    return $true
}
