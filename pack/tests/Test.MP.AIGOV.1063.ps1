function Test-MPAIGOV1063 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents in Production environments that weren't deployed from a managed solution.
    .DESCRIPTION
    Reads each published agent's properties.isManaged (whether the agent is part of a managed Dataverse
    solution, a preview field) and its environment type from the Power Platform inventory through Azure
    Resource Graph. An agent fails when its environment type is Production and isManaged is false. Microsoft's
    ALM guidance is to build in development, validate in test and deploy to production as managed solutions
    only. Agents outside Production environments are not flagged. Agent Builder agents with no isManaged value
    are listed and not judged; any other Production agent with no value wasn't read, so a run with no findings
    is then skipped as a partial check. A published agent that isn't known to be managed and whose environment isn't listed in the
    inventory can't be judged, so the run doesn't pass. No published agents in Production is a pass.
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

    # An agent whose environment isn't listed (or has no type) may be in Production, so it wasn't judged.
    # Managed agents pass wherever they are, and Agent Builder agents have no value to judge.
    $Unlisted = @($Published | Where-Object {
            -not [string]$EnvironmentById[[string]$_.environmentId].environmentType -and $_.managedSolution -ne $true -and
            -not ($null -eq $_.managedSolution -and [string]$_.createdIn -match 'Agent Builder')
        })
    # No value in Production: Agent Builder agents have none by design; for any other agent it wasn't read.
    $NoValue = @($InProduction | Where-Object { $null -eq $_.managedSolution })
    $Builder = @($NoValue | Where-Object { [string]$_.createdIn -match 'Agent Builder' })
    $Unread = @($NoValue | Where-Object { [string]$_.createdIn -notmatch 'Agent Builder' })
    $Note = if ($Builder.Count -gt 0) { "Not judged: $($Builder.Count) Agent Builder agent(s) in Production with no managed solution value: $(@($Builder | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
    $Gaps = @(@(
            $Inventory.CoverageGap
            if ($Unlisted.Count -gt 0) { "The inventory didn't list the environment (or its type) of $($Unlisted.Count) published agent(s), so they weren't judged: $(@($Unlisted | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
            if ($Unread.Count -gt 0) { "The inventory gave no managed solution value for $($Unread.Count) published agent(s) in Production: $(@($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
        ) | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps + @($Note | Where-Object { $_ })) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result ((@("Well done. None of the $($InProduction.Count - $NoValue.Count) published Copilot Studio agent(s) checked in Production environments are unmanaged.", $Note) | Where-Object { $_ }) -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($InProduction.Count) published Copilot Studio agent(s) in Production environments that aren't part of a managed solution."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Last published'
        $Gaps
        $Note
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
