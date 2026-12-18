function Test-MPAIGOV1061 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents whose owner is disabled, deleted or missing in Microsoft Entra ID.
    .DESCRIPTION
    Reads the owner of each published agent from the Power Platform inventory (Azure Resource Graph), then
    looks each distinct owner up in Microsoft Graph (GET users/{id}, accountEnabled). An agent fails when its
    owner doesn't exist any more (404), the account is disabled, or the inventory has no owner. On a 404 the
    ID is also looked up in directoryObjects (needs Directory.Read.All): an owner that is some other kind of
    object is listed as unchecked, not as deleted. Without that permission it counts as deleted. Nobody is
    then accountable for the agent. Microsoft documents a Power Platform API call to reassign ownership of
    orphaned agents. Owners that can't be read are listed for information; if none can be read, the test
    skips. No published agents is a pass.
    .EXAMPLE
    Test-MPAIGOV1061
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-api-reassign-ownership-orphaned-agent
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1061',
        Title        = 'Published Copilot Studio agents should have an active owner',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Service      = ('Graph', 'Azure'),
        Permission   = ('Graph:Role:AI Reader | Graph:Role:Global Reader', 'Graph:Scope:User.Read.All'),
        Tag          = 'AIGOV.IdentityOwnership',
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
    if ($Published.Count -eq 0) {
        $Gaps = @($Inventory.CoverageGap | Where-Object { $_ })
        if ($Gaps.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
            return $null
        }
        Add-MtTestResultDetail -Result 'No published Copilot Studio agents were found.'
        return $true
    }

    # One lookup per distinct owner: Active, Disabled, Missing (404), NotUser or Unread.
    $OwnerState = @{}
    foreach ($OwnerId in @($Published.ownerId | Where-Object { $_ } | Sort-Object -Unique)) {
        $OwnerState[$OwnerId] = try {
            $User = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "users/$OwnerId" -Select @('id', 'accountEnabled')
            if ($User.accountEnabled -eq $false) { 'Disabled' } else { 'Active' }
        } catch {
            if (Test-AIGovNotFoundError -ErrorRecord $_) {
                # Not a user. It may be another kind of directory object rather than a deleted owner.
                $Object = try {
                    Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "directoryObjects/$OwnerId"
                } catch {
                    Write-Verbose "Couldn't resolve owner $OwnerId as a directory object: $($_.Exception.Message)"
                }
                if ($Object.'@odata.type' -and $Object.'@odata.type' -ne '#microsoft.graph.user') { 'NotUser' } else { 'Missing' }
            } else {
                Write-Verbose "Couldn't read owner $OwnerId`: $($_.Exception.Message)"
                'Unread'
            }
        }
    }

    $Rows = @(
        foreach ($Agent in $Published) {
            $State = if (-not [string]$Agent.ownerId) { 'No owner' } else { $OwnerState[[string]$Agent.ownerId] }
            $Agent | Select-Object `
                @{ n = 'Agent'; e = { $_.displayName } },
                @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
                @{ n = 'Owner'; e = { $_.ownerId } },
                @{ n = 'Owner state'; e = { $State } }
        }
    )
    $Findings = @($Rows | Where-Object { $_.'Owner state' -in 'Disabled', 'Missing', 'No owner' })
    $Unread = @($Rows | Where-Object { $_.'Owner state' -eq 'Unread' })

    if ($Unread.Count -eq $Rows.Count) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't read any agent owner in Microsoft Graph. Maester needs User.Read.All."
        return $null
    }
    $Note = if ($Unread.Count -gt 0) { "Couldn't read the owner of $($Unread.Count) agent(s): $(@($Unread.Agent) -join ', ')." }

    $NotUser = @($Rows | Where-Object { $_.'Owner state' -eq 'NotUser' })
    $NotUserNote = if ($NotUser.Count -gt 0) { "The owner of $($NotUser.Count) agent(s) is a directory object that isn't a user, so whether someone is accountable couldn't be checked: $(@($NotUser | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.Agent }) -join ', ')." }
    $Gaps = @($Note, $NotUserNote, $Inventory.CoverageGap | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Rows.Count - $Unread.Count - $NotUser.Count) published Copilot Studio agent(s) checked have an active owner."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Rows.Count) published Copilot Studio agent(s) whose owner is disabled, deleted or missing."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Owner state'
        $Gaps
    ) | Where-Object { $_ }
    Add-MtTestResultDetail -Result ($Result -join "`n`n") -Severity 'Medium'
    return $false
}
