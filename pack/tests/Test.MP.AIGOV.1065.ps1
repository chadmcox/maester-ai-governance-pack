function Test-MPAIGOV1065 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents that can use public web search as a knowledge source.
    .DESCRIPTION
    Reads properties.isWebSearchEnabledForKnowledge (a preview field) of each published agent from the Power
    Platform inventory through Azure Resource Graph. An agent with it on can answer from the public web, so
    its answers can include content you don't control, and user prompts leave your tenant to reach the search
    service. This is a review list, not proof of a misconfiguration: web search is sometimes the point of the
    agent. No published agents is a pass.
    .EXAMPLE
    Test-MPAIGOV1065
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
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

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
    $Findings = @(
        $Published | Where-Object { $_.webSearchKnowledge -eq $true } | Select-Object `
            @{ n = 'Agent'; e = { $_.displayName } },
            @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
            @{ n = 'Owner'; e = { $_.ownerId } },
            @{ n = 'Authentication'; e = { $_.authentication } }
    )

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. None of the $($Published.Count) published Copilot Studio agent(s) use public web search as a knowledge source."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) with public web search turned on as a knowledge source."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Authentication'
        'This is a review list: confirm each agent is meant to answer from the public web.'
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
