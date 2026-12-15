function Test-MPAIGOV1064 {
    <#
    .SYNOPSIS
    Finds environments that host published Copilot Studio agents but belong to no environment group.
    .DESCRIPTION
    Reads each environment's environmentGroupId from the Power Platform inventory through Azure Resource
    Graph. An environment fails when at least one published agent runs in it and it has no environment group.
    Environment groups are how sharing limits, connector policies and other rules are applied to many
    environments at once, and a rule set on a group overrides the same setting on its environments. A published
    agent whose environment isn't listed in the inventory can't be judged, so the run doesn't pass. No
    published agents is a pass.
    .EXAMPLE
    Test-MPAIGOV1064
    .LINK
    https://learn.microsoft.com/power-platform/admin/environment-groups
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1064',
        Title        = 'Environments that host published Copilot Studio agents should belong to an environment group',
        Product      = 'azure',
        Feature      = 'environments',
        Area         = 'ai',
        ResourceType = 'AzureResource',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:CM-2',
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

    $EnvironmentNames = @{}
    foreach ($Environment in $Inventory.Environments) { $EnvironmentNames[[string]$Environment.environmentId] = [string]$Environment.environmentName }
    $Published = @($Inventory.Agents | Where-Object { [string]$_.lastPublishedAt })

    $Findings = @(
        foreach ($Environment in $Inventory.Environments) {
            $Agents = @($Published | Where-Object { [string]$_.environmentId -eq [string]$Environment.environmentId })
            if ($Agents.Count -gt 0 -and -not [string]$Environment.environmentGroupId) {
                $Environment | Select-Object `
                    @{ n = 'Environment'; e = { $_.environmentName } },
                    @{ n = 'Type'; e = { $_.environmentType } },
                    @{ n = 'Managed'; e = { if ($_.isManaged -eq $true) { 'Yes' } elseif ($_.isManaged -eq $false) { 'No' } else { '' } } },
                    @{ n = 'Published agents'; e = { $Agents.Count } }
            }
        }
    )

    $Listed = @($Inventory.Environments | ForEach-Object { [string]$_.environmentId })
    $Unlisted = @($Published | Where-Object { [string]$_.environmentId -notin $Listed })
    $Gaps = @(
        $Inventory.CoverageGap
        if ($Unlisted.Count -gt 0) { "The inventory didn't list the environment of $($Unlisted.Count) published agent(s), so their environment group is unknown: $(@($Unlisted | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
    ) | Where-Object { $_ }
    $Gaps = @($Gaps)
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. Every environment that hosts a published Copilot Studio agent ($($Published.Count) agent(s)) belongs to an environment group."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) environment(s) that host published Copilot Studio agents but belong to no environment group."
        $Findings | Sort-Object Environment | ConvertTo-AIGovMarkdownTable -Property 'Environment', 'Type', 'Managed', 'Published agents'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
