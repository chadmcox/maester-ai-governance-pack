function Test-MPAIGOV1005 {
    <#
    .SYNOPSIS
    Finds classic Copilot Studio service principals with no corresponding Agent ID registration.
    .DESCRIPTION
    Identifies service principals tagged as Copilot Studio agents (AgentCreatedBy:CopilotStudio,
    AgenticApp, AIAgentBuilder, AgenticInstance, or a power-virtual-agents-* tag) that are not
    themselves Agent Identities or Agent Identity Blueprint Principals. Microsoft documents an in-place
    migration (preview) for Copilot Studio agents that use an app-registration identity and says it migrates
    them automatically; to migrate one sooner, use the recommendation in the Power Platform admin center or
    the Power Platform agent identity migration API. That migration covers Copilot Studio agents, not every
    service principal this test can list. Tag-based, not a cross-reference against a separate bot list. Graph only, no
    Agent 365 license required.

    AIGOV.KnownAgentAppIds (optional) lists app IDs you know belong to agents. A listed app whose service
    principal isn't an agent identity or blueprint principal is reported too (Medium), whatever its tags.
    .EXAMPLE
    Test-MPAIGOV1005
    .LINK
    https://learn.microsoft.com/graph/api/serviceprincipal-list?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/govern-migrate-api-entra-agent-identity
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1005',
        Title        = 'Classic Copilot Studio service principal has no corresponding Agent ID registration (Preview)',
        Product      = 'entra',
        Feature      = 'agents-without-agent-id',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Info',
        Permission   = ('Graph:Scope:Application.Read.All', 'Graph:Scope:AgentIdentity.Read.All', 'Graph:Scope:AgentIdentityBlueprintPrincipal.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.IdentityOwnership',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.KnownAgentAppIds')]
        [string[]]$KnownAgentAppIds = @()
    )

    try {
        Write-Verbose 'Reading Agent Identities and Blueprint Principals to exclude them from the classic tag search.'
        $AgentIdObjectIds = @{}
        @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' -Select @('id')
        ) | ForEach-Object { $AgentIdObjectIds[[string]$_.id] = $true }
        @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal' -Select @('id')
        ) | ForEach-Object { $AgentIdObjectIds[[string]$_.id] = $true }

        # Each tag filter is a separate call; servicePrincipals does not support a single 'any of these
        # tags' filter. Results are merged and de-duplicated by object ID below.
        #
        # No ConsistencyLevel/$count=true needed here: per Microsoft Learn's advanced-queries
        # reference (https://learn.microsoft.com/en-us/graph/aad-advanced-queries, servicePrincipal
        # properties table), tags/any(p:p) supports both eq and startsWith as "Default+Advanced",
        # meaning both already work without the advanced query parameters.
        $TagFilters = @(
            "tags/any(t:t eq 'AgentCreatedBy:CopilotStudio')"
            "tags/any(t:t eq 'AgenticApp')"
            "tags/any(t:t eq 'AIAgentBuilder')"
            "tags/any(t:t eq 'AgenticInstance')"
            "tags/any(t:startswith(t,'power-virtual-agents-'))"
        )

        $ClassicAgents = @{}
        foreach ($TagFilter in $TagFilters) {
            $TaggedSps = @(
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals' `
                    -Filter $TagFilter -Select @('id', 'appId', 'displayName', 'tags')
            )
            foreach ($Match in $TaggedSps) {
                $ObjectId = [string]$Match.id
                if ([string]::IsNullOrWhiteSpace($ObjectId)) { continue }
                if ($AgentIdObjectIds.ContainsKey($ObjectId)) { continue }
                $ClassicAgents[$ObjectId] = $Match
            }
        }

        $KnownCount = 0
        $KnownIds = @($KnownAgentAppIds | Where-Object { $_ -as [guid] } | Sort-Object -Unique)
        foreach ($AppId in $KnownIds) {
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals' -Filter "appId eq '$AppId'" -Select @('id', 'appId', 'displayName') |
                Where-Object { $_ -and $_.id -and -not $AgentIdObjectIds.ContainsKey([string]$_.id) } | ForEach-Object {
                    $ClassicAgents[[string]$_.id] = $_
                    $KnownCount++
                }
        }

        Write-Verbose "Found $($ClassicAgents.Count) classic Copilot Studio service principal(s) without an Agent ID registration."

        if ($ClassicAgents.Count -eq 0) {
            $Known = if ($KnownIds.Count -gt 0) { " None of the $($KnownIds.Count) app ID(s) in AIGOV.KnownAgentAppIds has a service principal outside Agent ID." } else { '' }
            Add-MtTestResultDetail -Result (
                "Well done. No service principal with a Copilot Studio agent tag is missing an Agent ID registration. Agents without one of those tags aren't found by this check.$Known"
            )
            return $true
        }

        $Result = "Found $($ClassicAgents.Count) service principal(s) (classic Copilot Studio or known agents) with no Agent ID registration."
        $Result += "`n`nMicrosoft says it is moving Copilot Studio agents that use an app registration to Agent ID. To migrate one sooner, use the recommendation in the Power Platform admin center (Actions > Recommendations) or the Power Platform agent identity migration API (preview)."
        if ($KnownCount -gt 0) {
            $Result += "`n`n$KnownCount of these are on AIGOV.KnownAgentAppIds: move them to a blueprint and agent identity."
        }
        $Result += "`n`n| Object ID | App ID | Display name |"
        $Result += "`n| --- | --- | --- |"
        foreach ($Agent in $ClassicAgents.Values) {
            $DisplayName = [string]$Agent.displayName
            if ([string]::IsNullOrWhiteSpace($DisplayName)) { $DisplayName = '(unnamed)' }
            $DisplayName = ConvertTo-AIGovMarkdownCell -Text $DisplayName
            $Result += "`n| $([string]$Agent.id) | $([string]$Agent.appId) | $DisplayName |"
        }

        $Severity = if ($KnownCount -gt 0) { 'Medium' } else { 'Info' }
        Add-MtTestResultDetail -Result $Result -Severity $Severity
        return $false
    } catch {
        $ErrorRecord = $_
    }

    if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
    } else {
        Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
    }
    return $null
}
