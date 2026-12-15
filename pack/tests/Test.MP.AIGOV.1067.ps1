function Test-MPAIGOV1067 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents with no active Microsoft Entra agent identity.
    .DESCRIPTION
    Reads properties.entraAgentId of each published agent (a preview field) from the Power Platform inventory
    through Azure Resource Graph, then looks that ID up in Microsoft Graph (GET servicePrincipals/{id},
    accountEnabled). An agent fails when it has no Entra agent identity, the identity no longer exists (404) or
    it is disabled. Agents that share one identity can't be told apart in sign-in logs, and an agent with no
    identity can't be covered by Conditional Access, sponsors or access reviews. CISA, NSA and their partners
    ask for a verified identity for each agent. Identities that can't be read are listed for information; if
    none can be read, the test skips. No published agents is a pass.
    .EXAMPLE
    Test-MPAIGOV1067
    .LINK
    https://learn.microsoft.com/entra/agent-id/identity-platform/what-is-agent-id
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1067',
        Title        = 'Published Copilot Studio agents should have an active Microsoft Entra agent identity',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:IA-4',
        Service      = 'Azure',
        Permission   = ('Graph:Role:AI Reader | Graph:Role:Global Reader', 'Graph:Application:Application.Read.All'),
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

    # One lookup per distinct identity: Active, Disabled, Missing (404) or Unread.
    $IdentityState = @{}
    foreach ($IdentityId in @($Published.entraAgentId | Where-Object { $_ } | Sort-Object -Unique)) {
        $IdentityState[$IdentityId] = try {
            $Identity = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$IdentityId" -Select @('id', 'accountEnabled')
            if ($Identity.accountEnabled -eq $false) { 'Disabled' } else { 'Active' }
        } catch {
            if (Test-AIGovNotFoundError -ErrorRecord $_) { 'Missing' } else { Write-Verbose "Couldn't read identity $IdentityId`: $($_.Exception.Message)"; 'Unread' }
        }
    }

    $Rows = @(
        foreach ($Agent in $Published) {
            $State = if (-not [string]$Agent.entraAgentId) { 'No identity' } else { $IdentityState[[string]$Agent.entraAgentId] }
            $Agent | Select-Object `
                @{ n = 'Agent'; e = { $_.displayName } },
                @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
                @{ n = 'Owner'; e = { $_.ownerId } },
                @{ n = 'Identity state'; e = { $State } }
        }
    )
    $Findings = @($Rows | Where-Object { $_.'Identity state' -in 'Disabled', 'Missing', 'No identity' })
    $Unread = @($Rows | Where-Object { $_.'Identity state' -eq 'Unread' })

    if ($Unread.Count -eq $Rows.Count) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't read any agent identity in Microsoft Graph. Maester needs Application.Read.All or Directory.Read.All."
        return $null
    }
    $Note = if ($Unread.Count -gt 0) { "Couldn't read the identity of $($Unread.Count) agent(s): $(@($Unread.Agent) -join ', ')." }

    $Gaps = @($Note, $Inventory.CoverageGap | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Rows.Count - $Unread.Count) published Copilot Studio agent(s) checked have an active Microsoft Entra agent identity."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Rows.Count) published Copilot Studio agent(s) with no active Microsoft Entra agent identity."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Identity state'
        $Gaps
    ) | Where-Object { $_ }
    Add-MtTestResultDetail -Result ($Result -join "`n`n") -Severity 'Low'
    return $false
}
