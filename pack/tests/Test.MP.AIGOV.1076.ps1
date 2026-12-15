function Test-MPAIGOV1076 {
    <#
    .SYNOPSIS
    Finds blueprints whose credentials are shared by more agent identities than you allow.
    .DESCRIPTION
    The blueprint holds the credentials for all of its agent identities, so it is the boundary that one stolen
    credential reaches. Counts agent identities by agentIdentityBlueprintId (v1.0) and fails each blueprint with
    more than MaxIdentitiesPerBlueprint (AIGOV.MaxAgentIdentitiesPerBlueprint, default 10). The default is this
    pack's, not a Microsoft limit.

    The test can't tell whether agents that share a blueprint handle data of different sensitivity. Review that
    by hand.
    .EXAMPLE
    Test-MPAIGOV1076
    .LINK
    https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1076',
        Title        = 'Agent identities sharing one blueprint credential should stay under your limit',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Application',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:IA-5',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:AgentIdentity.Read.All', 'Graph:Application:AgentIdentityBlueprint.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.IdentityOwnership',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.MaxAgentIdentitiesPerBlueprint')]
        [ValidateRange(1, 100000)]
        [int]$MaxIdentitiesPerBlueprint = 10
    )

    try {
        $Identities = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' -Select @('id', 'agentIdentityBlueprintId') | Where-Object { $_ -and $_.id })
        $Names = @{}
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'applications/microsoft.graph.agentIdentityBlueprint' -Select @('appId', 'displayName') |
            Where-Object { $_ -and $_.appId } | ForEach-Object { $Names[[string]$_.appId] = [string]$_.displayName }
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identities and blueprints (403). Confirm the AgentIdentity.Read.All and AgentIdentityBlueprint.Read.All permissions before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Findings = @(
        $Identities | Where-Object { $_.agentIdentityBlueprintId } | Group-Object -Property { [string]$_.agentIdentityBlueprintId } |
            Where-Object { $_.Count -gt $MaxIdentitiesPerBlueprint } | Sort-Object Count -Descending |
            Select-Object @{ n = 'Blueprint'; e = { if ($Names[$_.Name]) { $Names[$_.Name] } else { '(not registered in this tenant)' } } },
                @{ n = 'Blueprint app ID'; e = { $_.Name } }, @{ n = 'Agent identities'; e = { $_.Count } }
    )

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. No blueprint has more than $MaxIdentitiesPerBlueprint agent identities ($($Identities.Count) identities checked)."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) blueprint(s) with more than $MaxIdentitiesPerBlueprint agent identities. One stolen blueprint credential reaches all of them."
        $Findings | ConvertTo-AIGovMarkdownTable -Property 'Blueprint', 'Blueprint app ID', 'Agent identities'
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
