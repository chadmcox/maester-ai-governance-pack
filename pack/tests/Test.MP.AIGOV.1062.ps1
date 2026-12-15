function Test-MPAIGOV1062 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents deployed to a channel that isn't on your approved list.
    .DESCRIPTION
    Reads each published agent's channels (properties.channels, a preview field with the channel display
    names) from the Power Platform inventory through Azure Resource Graph. A channel fails when its name
    matches none of the entries in AIGOV.ApprovedAgentChannels (wildcards allowed, case-insensitive). The
    default list is Teams, SharePoint and Microsoft 365 Copilot; add any other channel you accept, such as
    "Direct Line Channels" for a custom website or app. Channel display names beyond Teams, SharePoint and
    Direct Line Channels have not been seen live, so a name that doesn't match is listed for you to approve
    or remove. A published agent with no channels in the inventory can't be judged, so the test skips as a
    partial check when nothing else is found. An empty list skips the test. No published agents is a pass.
    .PARAMETER ApprovedChannels
    Channel names agents may be published to. Wildcards allowed.
    .EXAMPLE
    Test-MPAIGOV1062
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-data-loss-prevention
    .LINK
    https://learn.microsoft.com/power-platform/admin/advanced-connector-policies
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1062',
        Title        = 'Published Copilot Studio agents should only use approved channels',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:CM-7',
        Service      = 'Azure',
        Permission   = 'Graph:Role:AI Reader | Graph:Role:Global Reader',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedAgentChannels')]
        [string[]]$ApprovedChannels = @('Teams', 'SharePoint', 'Microsoft 365 Copilot')
    )

    $ApprovedChannels = @($ApprovedChannels | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($ApprovedChannels.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Set AIGOV.ApprovedAgentChannels to the channels you allow, for example 'Teams', 'SharePoint'."
        return $null
    }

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

    $NoChannels = [System.Collections.Generic.List[string]]::new()
    $Findings = @(
        foreach ($Agent in $Published) {
            $Channels = @($Agent.channels | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
            # Learn doesn't say an empty value means the agent has no channel.
            if ($Channels.Count -eq 0) { $NoChannels.Add((ConvertTo-AIGovMarkdownCell -Text $Agent.displayName)) }
            $Unapproved = @($Channels | Where-Object { $Name = $_; -not @($ApprovedChannels | Where-Object { $Name -like $_ }) })
            if ($Unapproved.Count -gt 0) {
                $Agent | Select-Object `
                    @{ n = 'Agent'; e = { $_.displayName } },
                    @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
                    @{ n = 'Owner'; e = { $_.ownerId } },
                    @{ n = 'Channels not approved'; e = { $Unapproved -join ', ' } }
            }
        }
    )

    $ChannelNote = if ($NoChannels.Count -gt 0) { "The inventory returned no channels for $($NoChannels.Count) published agent(s), so they couldn't be checked: $($NoChannels -join ', ')." }
    $Gaps = @($ChannelNote, $Inventory.CoverageGap | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Published.Count) published Copilot Studio agent(s) only use approved channels ($($ApprovedChannels -join ', '))."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) on a channel that isn't approved."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Channels not approved'
        "Approved channels: $($ApprovedChannels -join ', '). Change them with the AIGOV.ApprovedAgentChannels setting."
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
