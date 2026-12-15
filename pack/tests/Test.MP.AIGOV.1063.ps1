function Test-MPAIGOV1063 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents in Production environments that weren't deployed from a managed solution.
    .DESCRIPTION
    Reads each published agent's properties.isManaged (whether the agent is part of a managed Dataverse
    solution, a preview field) and its environment type from the Power Platform inventory through Azure
    Resource Graph. An agent fails when its environment type is Production and isManaged is false. Microsoft's
    ALM guidance is to build in development, validate in test and deploy to production as managed solutions
    only. Agents with no isManaged value (Agent Builder agents) and agents outside Production environments are
    not flagged. No published agents in Production is a pass.
    .EXAMPLE
    Test-MPAIGOV1063
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/guidance/manage-checklist
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1063',
        Title        = 'Published Copilot Studio agents in Production should be deployed as managed solutions',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:CM-3',
        Service      = 'Azure',
        Permission   = 'Graph:Role:AI Reader | Graph:Role:Global Reader',
        Tag          = ('AIGOV.Environments', 'AIGOV.Lifecycle'),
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

    $EnvironmentById = @{}
    foreach ($Environment in $Inventory.Environments) { $EnvironmentById[[string]$Environment.environmentId] = $Environment }
    $InProduction = @($Published | Where-Object { [string]$EnvironmentById[[string]$_.environmentId].environmentType -eq 'Production' })
    $Findings = @(
        $InProduction | Where-Object { $null -ne $_.managedSolution -and $_.managedSolution -eq $false } | Select-Object `
            @{ n = 'Agent'; e = { $_.displayName } },
            @{ n = 'Environment'; e = { $EnvironmentNames[[string]$_.environmentId] } },
            @{ n = 'Owner'; e = { $_.ownerId } },
            @{ n = 'Last published'; e = { $_.lastPublishedAt } }
    )

    $Gaps = @($Inventory.CoverageGap | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. None of the $($InProduction.Count) published Copilot Studio agent(s) in Production environments are unmanaged."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($InProduction.Count) published Copilot Studio agent(s) in Production environments that aren't part of a managed solution."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Last published'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
