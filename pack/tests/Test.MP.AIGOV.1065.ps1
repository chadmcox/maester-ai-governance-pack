function Test-MPAIGOV1065 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents that can use public web search as a knowledge source.
    .DESCRIPTION
    Reads properties.isWebSearchEnabledForKnowledge (a preview field) of each published agent from the Power
    Platform inventory through Azure Resource Graph. An agent with it on can answer from the public web, so
    its answers can include content you don't control, and user prompts leave your tenant to reach the search
    service. Web search is sometimes the point of the agent, so list the agents you accept in
    AIGOV.ApprovedWebSearchAgents; they no longer fail. Entries are agent IDs, not display names, because names
    can repeat. With the setting empty, every published agent with web search on is listed. An unapproved agent with
    no value wasn't read, so a run with no findings is then skipped as a partial check. No published agents is a pass.
    .PARAMETER ApprovedAgentIds
    Agent IDs (the inventory item ID) that may use public web search.
    .EXAMPLE
    Test-MPAIGOV1065
    .EXAMPLE
    Test-MPAIGOV1065 -ApprovedAgentIds '00000000-0000-0000-0000-000000000000'
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/guidance/sec-gov-phase2
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1065',
        Title        = 'Published Copilot Studio agents should not use public web search unless approved',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:SC-7',
        Service      = 'Azure',
        Permission   = 'Graph:Role:AI Reader | Graph:Role:Global Reader',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedWebSearchAgents')]
        [string[]]$ApprovedAgentIds = @()
    )

    $ApprovedAgentIds = @($ApprovedAgentIds | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() })

    try {
        $Inventory = Get-AIGovCopilotStudioAgent
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for the Power Platform inventory." -SkippedError $_
        return $null
    }
    if ($null -eq $Inventory) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (Get-AIGovPowerPlatformSkipMessage)
        return $null
    }

    $EnvironmentNames = @{}
    foreach ($Environment in $Inventory.Environments) { $EnvironmentNames[[string]$Environment.environmentId] = [string]$Environment.environmentName }
    $Published = @($Inventory.Agents | Where-Object { [string]$_.lastPublishedAt })
    $WebSearch = @($Published | Where-Object { $_.webSearchKnowledge -eq $true })
    $Findings = @(
        $WebSearch | Where-Object { [string]$_.agentId -notin $ApprovedAgentIds } | Select-Object `
            @{ n = 'Agent'; e = { $_.displayName } },
            @{ n = 'Agent ID'; e = { $_.agentId } },
            @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
            @{ n = 'Owner'; e = { $_.ownerId } },
            @{ n = 'Authentication'; e = { $_.authentication } }
    )

    $ApprovedCount = $WebSearch.Count - $Findings.Count
    # An approved agent passes whatever the value is.
    $Unread = @($Published | Where-Object { $null -eq $_.webSearchKnowledge -and [string]$_.agentId -notin $ApprovedAgentIds })
    $Gaps = @(@(
            $Inventory.CoverageGap
            if ($Unread.Count -gt 0) { "The inventory gave no web search value for $($Unread.Count) published agent(s): $(@($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
        ) | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        $Pass = if ($ApprovedCount -gt 0) {
            "Well done. $ApprovedCount of $($Published.Count) published Copilot Studio agent(s) use public web search, and all of them are listed in AIGOV.ApprovedWebSearchAgents."
        } else {
            "Well done. None of the $(@($Published | Where-Object { $null -ne $_.webSearchKnowledge }).Count) published Copilot Studio agent(s) checked use public web search as a knowledge source."
        }
        Add-MtTestResultDetail -Result $Pass
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) with public web search turned on and not approved. Approved agents using web search: $ApprovedCount."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Agent ID', 'Environment', 'Owner', 'Authentication'
        'Turn web search off, or add the agent ID to AIGOV.ApprovedWebSearchAgents if the agent is meant to answer from the public web.'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
