function Test-MPAIGOV1060 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents that run in the default environment or in an environment that isn't managed.
    .DESCRIPTION
    Reads the Power Platform inventory through Azure Resource Graph and matches each published agent's
    environmentId to the environment record. An agent fails when its environment is the Default one, or
    when isManaged is false. An agent whose environment isn't in the inventory, or has no isManaged value,
    is listed as unchecked, and a run with no findings then skips as a partial check. Managed environments are where Power Platform governance (sharing limits,
    data policies per environment group, usage insights) is enforced, and the default environment is open
    to every licensed user. No
    Copilot Studio agents is a pass; an inventory that can't be read is a skip.
    .EXAMPLE
    Test-MPAIGOV1060
    .LINK
    https://learn.microsoft.com/power-platform/admin/managed-environment-overview
    .LINK
    https://learn.microsoft.com/power-platform/admin/inventory-schema#environments
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1060',
        Title        = 'Published Copilot Studio agents should run in managed environments, not the default environment',
        Product      = 'azure',
        Feature      = 'environments',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:CM-7',
        Service      = 'Azure',
        Permission   = 'Graph:Role:AI Reader | Graph:Role:Global Reader',
        Tag          = 'AIGOV.Environments',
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

    $EnvironmentById = @{}
    foreach ($Environment in $Inventory.Environments) { $EnvironmentById[[string]$Environment.environmentId] = $Environment }

    $Published = @($Inventory.Agents | Where-Object { [string]$_.lastPublishedAt })
    $NoEnvironment = [System.Collections.Generic.List[string]]::new()
    $NoManagedValue = [System.Collections.Generic.List[string]]::new()
    $Findings = @(
        foreach ($Agent in $Published) {
            $Environment = $EnvironmentById[[string]$Agent.environmentId]
            if ($null -eq $Environment) { $NoEnvironment.Add((ConvertTo-AIGovMarkdownCell -Text $Agent.displayName)); continue }
            $Reasons = @(
                if ([string]$Environment.environmentType -eq 'Default') { 'default environment' }
                if ($Environment.isManaged -eq $false) { 'environment is not managed' }
            )
            if ($Reasons.Count -eq 0 -and [string]::IsNullOrWhiteSpace([string]$Environment.isManaged)) {
                $NoManagedValue.Add((ConvertTo-AIGovMarkdownCell -Text $Agent.displayName))
            }
            if ($Reasons.Count -gt 0) {
                $Agent | Select-Object `
                    @{ n = 'Agent'; e = { $_.displayName } },
                    @{ n = 'Environment'; e = { $Environment.environmentName } },
                    @{ n = 'Type'; e = { $Environment.environmentType } },
                    @{ n = 'Owner'; e = { $_.ownerId } },
                    @{ n = 'Reason'; e = { $Reasons -join '; ' } }
            }
        }
    )

    $Gaps = @(@(
            $Inventory.CoverageGap
            if ($NoEnvironment.Count -gt 0) { "The environment of $($NoEnvironment.Count) published agent(s) isn't in the inventory, so they weren't checked: $($NoEnvironment -join ', ')." }
            if ($NoManagedValue.Count -gt 0) { "The inventory gave no isManaged value for the environment of $($NoManagedValue.Count) published agent(s): $($NoManagedValue -join ', ')." }
        ) | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Published.Count) published Copilot Studio agent(s) run in a managed environment other than the default one."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) in the default environment or an unmanaged environment."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Type', 'Owner', 'Reason'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
