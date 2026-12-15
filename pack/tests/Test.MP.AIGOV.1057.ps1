function Test-MPAIGOV1057 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents that don't require users to sign in.
    .DESCRIPTION
    Reads the Power Platform inventory through Azure Resource Graph (the inventory API itself refuses
    service principals). An agent fails when it has been published (lastPublishedAt is set) and its
    authentication mode is None, so anyone who can reach a channel can talk to it. Agent Builder agents with
    no authentication value (they sign in through Microsoft 365) are listed and not judged. Any other published
    agent with no value wasn't read, so a run with no findings is then skipped as a partial check. The inventory describes the published version, leaves out V1 agents, and refreshes within
    about 20 minutes. No Copilot Studio agents is a pass; an inventory that can't be read is a skip.
    .EXAMPLE
    Test-MPAIGOV1057
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory
    .LINK
    https://learn.microsoft.com/power-platform/admin/inventory-api
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1057',
        Title        = 'Published Copilot Studio agents should require authentication',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:IA-2',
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
        $Published | Where-Object { [string]$_.authentication -eq 'None' } | Select-Object `
            @{ n = 'Agent'; e = { $_.displayName } },
            @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
            @{ n = 'Owner'; e = { $_.ownerId } },
            @{ n = 'Last published'; e = { $_.lastPublishedAt } },
            @{ n = 'Channels'; e = { (@($_.channels) | Where-Object { $_ }) -join ', ' } }
    )

    # No value: Agent Builder agents have none by design; for any other agent it wasn't read.
    $NoValue = @($Published | Where-Object { -not [string]$_.authentication })
    $Builder = @($NoValue | Where-Object { [string]$_.createdIn -match 'Agent Builder' })
    $Unread = @($NoValue | Where-Object { [string]$_.createdIn -notmatch 'Agent Builder' })
    $Note = if ($Builder.Count -gt 0) { "Not judged: $($Builder.Count) Agent Builder agent(s) with no authentication value: $(@($Builder | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
    $Gaps = @(@(
            $Inventory.CoverageGap
            if ($Unread.Count -gt 0) { "The inventory gave no authentication value for $($Unread.Count) published agent(s): $(@($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
        ) | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps + @($Note | Where-Object { $_ })) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result ((@("Well done. None of the $($Published.Count - $NoValue.Count) published Copilot Studio agent(s) checked allow access without authentication.", $Note) | Where-Object { $_ }) -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) with authentication set to None."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Last published', 'Channels'
        'Owner is an Entra object ID. The inventory reflects the published version of each agent.'
        $Gaps
        $Note
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'High'
    return $false
}
