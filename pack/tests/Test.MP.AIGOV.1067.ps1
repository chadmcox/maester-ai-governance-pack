function Test-MPAIGOV1067 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents with no active Microsoft Entra agent identity.
    .DESCRIPTION
    Reads properties.entraAgentId, entraAppId and createdIn of each published agent from the Power Platform
    inventory through Azure Resource Graph, then looks that ID up in Microsoft Graph (GET servicePrincipals/{id},
    accountEnabled). An agent fails when it has no Entra agent identity, the identity no longer exists (404) or
    it is disabled. An agent with only an app registration (entraAppId) is reported as a legacy identity to
    migrate. Agent Builder agents have none of these identity properties, so they aren't judged; the result
    lists them. Agents that share one identity can't be told apart in sign-in logs, and an agent with no
    identity can't be covered by Conditional Access, sponsors or access reviews. CISA, NSA and their partners
    ask for a verified identity for each agent. Identities that can't be read are listed for information; if
    none can be read, the test skips. No published agents is a pass.
    .EXAMPLE
    Test-MPAIGOV1067
    .LINK
    https://learn.microsoft.com/entra/agent-id/identity-platform/what-is-agent-id
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory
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
        Service      = ('Graph', 'Azure'),
        Permission   = ('Graph:Role:AI Reader | Graph:Role:Global Reader', 'Graph:Scope:Application.Read.All | Graph:Scope:Directory.Read.All'),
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

    # Learn: none of the identity properties apply to Agent Builder agents, so there is nothing to judge.
    $Builder = @($Published | Where-Object { -not [string]$_.entraAgentId -and [string]$_.createdIn -match 'Agent Builder' })
    $BuilderNote = if ($Builder.Count -gt 0) {
        "$($Builder.Count) published Agent Builder agent(s) have no identity properties and weren't judged: $(($Builder | Sort-Object displayName | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')."
    }
    $Published = @($Published | Where-Object { [string]$_.entraAgentId -or [string]$_.createdIn -notmatch 'Agent Builder' })
    if ($Published.Count -eq 0) {
        $Gaps = @($Inventory.CoverageGap | Where-Object { $_ })
        if ($Gaps.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps + @($BuilderNote | Where-Object { $_ })) -join ' ')
            return $null
        }
        Add-MtTestResultDetail -Result "No published Copilot Studio agents with identity properties to check. $BuilderNote"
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
            $State = if ([string]$Agent.entraAgentId) { $IdentityState[[string]$Agent.entraAgentId] }
                elseif ([string]$Agent.entraAppId) { 'Legacy app registration - migrate' }
                else { 'No identity' }
            $Agent | Select-Object `
                @{ n = 'Agent'; e = { $_.displayName } },
                @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
                @{ n = 'Owner'; e = { $_.ownerId } },
                @{ n = 'Identity state'; e = { $State } }
        }
    )
    $Findings = @($Rows | Where-Object { $_.'Identity state' -in 'Disabled', 'Missing', 'No identity', 'Legacy app registration - migrate' })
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
            (@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps + @($BuilderNote | Where-Object { $_ })) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result ((@("Well done. All $($Rows.Count - $Unread.Count) published Copilot Studio agent(s) checked have an active Microsoft Entra agent identity.", $BuilderNote) | Where-Object { $_ }) -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Rows.Count) published Copilot Studio agent(s) with no active Microsoft Entra agent identity."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Identity state'
        $Gaps
        $BuilderNote
    ) | Where-Object { $_ }
    Add-MtTestResultDetail -Result ($Result -join "`n`n") -Severity 'Low'
    return $false
}
