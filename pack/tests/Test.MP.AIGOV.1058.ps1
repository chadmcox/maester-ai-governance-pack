function Test-MPAIGOV1058 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents that makers shared with the entire tenant.
    .DESCRIPTION
    Reads the Power Platform inventory through Azure Resource Graph. An agent fails when it has been
    published and sharedWithViewers.entireTenant is true. Microsoft notes that this flag is set when a
    maker shared the agent with the whole tenant, even if an administrator never approved the sharing. An agent
    with no value wasn't read, so a run with no findings is then skipped as a partial check.
    No Copilot Studio agents is a pass; an inventory that can't be read is a skip.
    .EXAMPLE
    Test-MPAIGOV1058
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1058',
        Title        = 'Published Copilot Studio agents should not be shared with the entire tenant',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-6',
        Service      = 'Azure',
        Permission   = 'Graph:Role:AI Reader | Graph:Role:Global Reader',
        Tag          = 'AIGOV.AccessControl',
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
        $Published | Where-Object { $_.entireTenant -eq $true } | Select-Object `
            @{ n = 'Agent'; e = { $_.displayName } },
            @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
            @{ n = 'Owner'; e = { $_.ownerId } },
            @{ n = 'Authentication'; e = { $_.authentication } },
            @{ n = 'Channels'; e = { (@($_.channels) | Where-Object { $_ }) -join ', ' } }
    )

    $Unread = @($Published | Where-Object { $null -eq $_.entireTenant })
    $Gaps = @(@(
            $Inventory.CoverageGap
            if ($Unread.Count -gt 0) { "The inventory gave no tenant-wide sharing value for $($Unread.Count) published agent(s): $(@($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
        ) | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. None of the $($Published.Count) published Copilot Studio agent(s) are shared with the entire tenant."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) shared with the entire tenant."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Authentication', 'Channels'
        'The tenant-wide flag is set even when no administrator approved the sharing.'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
