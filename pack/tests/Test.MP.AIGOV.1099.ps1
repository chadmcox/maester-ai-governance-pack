function Test-MPAIGOV1099 {
    <#
    .SYNOPSIS
    Finds agent user accounts that no enabled Conditional Access policy applies to.
    .DESCRIPTION
    Microsoft Entra Conditional Access policies that target users don't apply to agent user accounts, and a
    policy that targets agent identities doesn't apply to the agent's user account. An agent user is covered
    only by a policy that targets agent users.

    Reads the agent users (GET /users/microsoft.graph.agentUser, v1.0) and the Conditional Access policies
    (GET /identity/conditionalAccess/policies, beta). A policy targets all agent users when
    conditions.users.includeUsers contains 'AllAgentIdUsers', the value in Microsoft's "Block agent's user
    account authentication" example. The test also accepts conditions.agents.includeAgentUsers containing
    'All' or 'AllAgentIdUsers', the shape Maester core's MT.1036 reads; Microsoft Learn doesn't document it.
    An agent user's object ID listed in either include list targets that agent user. An ID in
    conditions.users.excludeUsers or conditions.agents.excludeAgentUsers excludes it.

    An enabled agent user (accountEnabled not false) is covered when an enabled policy targets it and
    doesn't exclude it. Report-only and disabled policies don't count.

    - Pass: no agent users, or every enabled agent user is covered.
    - High: no enabled policy covers any agent user.
    - Medium: some enabled agent users are covered, others aren't.

    Target resources, conditions and grant controls aren't judged. MT.1181 checks for a policy that blocks
    high agent risk, and MP.AIGOV.1017 checks policies for agent identities.
    .EXAMPLE
    Test-MPAIGOV1099
    .LINK
    https://learn.microsoft.com/entra/identity/conditional-access/policy-agent-user
    .LINK
    https://learn.microsoft.com/entra/agent-id/disable-agent-identities
    .LINK
    https://learn.microsoft.com/graph/api/agentuser-list?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1099',
        Title        = 'Conditional Access should cover agent user accounts',
        Product      = 'entra',
        Feature      = 'conditional-access',
        Area         = 'ai',
        ResourceType = 'Agent',
        Control      = 'nist-800-53-r5:AC-2(12)',
        Permission   = ('Graph:Scope:Policy.Read.All', 'Graph:Scope:User.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading agent users.'
        $AgentUsers = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users/microsoft.graph.agentUser' `
                -Select @('id', 'displayName', 'userPrincipalName', 'accountEnabled') | Where-Object { $_ -and $_.id }
        )
        Write-Verbose 'Reading Conditional Access policies.'
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'identity/conditionalAccess/policies' `
                -Select @('id', 'displayName', 'state', 'conditions') | Where-Object { $null -ne $_ }
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read agent users or Conditional Access policies (403). Confirm the User.Read.All and Policy.Read.All permissions before re-running this check."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $AgentUserIds = @($AgentUsers | ForEach-Object { [string]$_.id })
    $Targeting = foreach ($Policy in $Policies) {
        $Users = $Policy.conditions.users
        $Agents = $Policy.conditions.agents
        $Included = @(@($Users.includeUsers) + @($Agents.includeAgentUsers) | Where-Object { $_ } | ForEach-Object { [string]$_ })
        $Excluded = @(@($Users.excludeUsers) + @($Agents.excludeAgentUsers) | Where-Object { $_ } | ForEach-Object { [string]$_ })
        $IncludesAll = ($Included -contains 'AllAgentIdUsers') -or (@($Agents.includeAgentUsers) -contains 'All')
        $Selected = @($Included | Where-Object { $_ -in $AgentUserIds })
        if (-not $IncludesAll -and $Selected.Count -eq 0) { continue }

        $Apps = @($Policy.conditions.applications.includeApplications | Where-Object { $_ } | ForEach-Object { [string]$_ })
        [pscustomobject]@{
            Name        = if ([string]::IsNullOrWhiteSpace([string]$Policy.displayName)) { "(unnamed) $([string]$Policy.id)" } else { [string]$Policy.displayName }
            State       = [string]$Policy.state
            IsEnabled   = ([string]$Policy.state -eq 'enabled')
            IncludesAll = $IncludesAll
            Selected    = $Selected
            Excluded    = @($Excluded | Where-Object { $_ -in $AgentUserIds })
            Resources   = if ($Apps.Count -gt 0) { $Apps -join ', ' } else { 'none listed' }
        }
    }
    $Targeting = @($Targeting)
    $Enabled = @($Targeting | Where-Object { $_.IsEnabled })
    $NotEnforced = @($Targeting | Where-Object { -not $_.IsEnabled })

    $Notes = @(
        if ($NotEnforced.Count -gt 0) {
            "$($NotEnforced.Count) polic(ies) target agent users but aren't enforced (report-only or off): " +
                (($NotEnforced | ForEach-Object { "$(ConvertTo-AIGovMarkdownCell -Text $_.Name) ($($_.State))" }) -join ', ') + '.'
        }
        $Narrow = @($Enabled | Where-Object { $_.Resources -ne 'All' })
        if ($Narrow.Count -gt 0) {
            "$($Narrow.Count) enabled agent user polic(ies) target resources other than All resources, so they apply only to those resources: " +
                (($Narrow | ForEach-Object { "$(ConvertTo-AIGovMarkdownCell -Text $_.Name) ($(ConvertTo-AIGovMarkdownCell -Text $_.Resources))" }) -join ', ') + '.'
        }
    )

    if ($AgentUsers.Count -eq 0) {
        $Result = 'Well done. There are no agent users, so no agent user account needs Conditional Access yet.'
        if ($Enabled | Where-Object { $_.IncludesAll }) { $Result += ' An enabled policy already targets all agent users.' }
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    $Active = @($AgentUsers | Where-Object { $_.accountEnabled -ne $false })
    if ($Active.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($AgentUsers.Count) agent user(s) are disabled, so none can sign in."
        return $true
    }
    $Covered = @{}
    foreach ($Item in $Enabled) {
        $InScope = if ($Item.IncludesAll) { $AgentUserIds } else { $Item.Selected }
        foreach ($Id in $InScope) {
            if ($Id -notin $Item.Excluded) { $Covered[$Id] = $true }
        }
    }
    $Uncovered = @($Active | Where-Object { -not $Covered.ContainsKey([string]$_.id) })
    $CoveredCount = $Active.Count - $Uncovered.Count

    $Disabled = $AgentUsers.Count - $Active.Count
    if ($Disabled -gt 0) { $Notes += "$Disabled disabled agent user(s) weren't judged." }

    if ($Uncovered.Count -eq 0) {
        $Result = @(
            "Well done. All $($Active.Count) enabled agent user(s) are covered by $($Enabled.Count) enabled Conditional Access polic(ies) that target agent users."
            $Notes
        ) -join "`n`n"
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    $Severity = if ($CoveredCount -eq 0) { 'High' } else { 'Medium' }
    $Lead = if ($CoveredCount -eq 0) {
        "No enabled Conditional Access policy applies to any of the $($Active.Count) enabled agent user(s). Policies for all users or for agent identities don't apply to agent user accounts. Create a policy that targets All agent users."
    } else {
        "$($Uncovered.Count) of $($Active.Count) enabled agent user(s) aren't covered by an enabled Conditional Access policy. Target All agent users, or add these agent users to a policy."
    }
    $Result = @(
        $Lead
        $Uncovered | Sort-Object displayName | Select-Object @{ n = 'Agent user'; e = { [string]$_.displayName } },
            @{ n = 'User principal name'; e = { [string]$_.userPrincipalName } }, @{ n = 'Object ID'; e = { [string]$_.id } } |
            ConvertTo-AIGovMarkdownTable -Property @('Agent user', 'User principal name', 'Object ID')
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity $Severity
    return $false
}
