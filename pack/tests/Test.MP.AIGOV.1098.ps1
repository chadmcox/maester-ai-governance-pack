function Test-MPAIGOV1098 {
    <#
    .SYNOPSIS
    Finds a tenant where no enabled agent identity lifecycle policy covers all agent identities with an enabled rule.
    .DESCRIPTION
    Reads GET /identityGovernance/lifecycleWorkflows/lifecyclePolicies (Microsoft Graph v1.0) and keeps the
    policies whose @odata.type is microsoft.graph.identityGovernance.agentIdentityLifecyclePolicy. Guest
    lifecycle policies come from the same list and are ignored.

    A policy counts when isEnabled is true, its scope covers all agent identities, and at least one of its
    rules has isEnabled true. Microsoft evaluates only enabled rules, so a policy with none never marks an
    identity non-compliant. A scope of null, or one of the allExcluding* subject sets, covers all agent
    identities (with exclusions). selectedObjectsSubjectSet and selectedAgentBuilderPlatformsSubjectSet
    cover only the selected identities or platforms. The default policy (policySource systemDefault) counts as
    having an enabled rule when no rules come back, because Microsoft fixes its inactivity behavior.

    - Pass: at least one enabled policy covers all agent identities and has an enabled rule.
    - High: no agent identity lifecycle policy exists, or none is enabled.
    - Medium: enabled policies exist, but each covers only selected agent identities or has no enabled rule.
    - Skip (partial): no enabled policy passes, and at least one enabled policy couldn't be judged because
      its rules weren't returned or its scope type isn't documented. Also skips when no policy is typed as an
      agent identity lifecycle policy but some returned no @odata.type.

    The list leaves out rules and policySource (live run, Dec 18, 2026), so a policy missing either is read on
    its own with GET .../lifecyclePolicies/{id}; if that read fails, the listed copy is judged as before.

    MP.AIGOV.1085 reads the per-identity result of these policies. This test reads the policies
    themselves. Lifecycle policies are preview. The list API is available in the global service only.
    .EXAMPLE
    Test-MPAIGOV1098
    .LINK
    https://learn.microsoft.com/graph/api/identitygovernance-lifecycleworkflowscontainer-list-lifecyclepolicies?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/api/resources/identitygovernance-agentidentitylifecyclepolicy?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/entra/id-governance/agent-lifecycle-policies
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1098',
        Title        = 'An enabled agent identity lifecycle policy should cover all agent identities',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Control      = 'nist-800-53-r5:AC-2(3)',
        Permission   = 'Graph:Scope:LifecyclePolicies-AgentId.Read.All',
        Service      = 'Graph',
        Tag          = ('AIGOV.Lifecycle', 'AIGOV.IdentityOwnership'),
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading lifecycle policies.'
        # The list doesn't support $select, so the whole policy is returned.
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'identityGovernance/lifecycleWorkflows/lifecyclePolicies' |
                Where-Object { $null -ne $_ }
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read lifecycle policies (403). Confirm the LifecyclePolicies-AgentId.Read.All permission before re-running this check."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $AgentPolicies = @($Policies | Where-Object { [string]$_.'@odata.type' -match '(?i)agentIdentityLifecyclePolicy$' })
    $Untyped = @($Policies | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.'@odata.type') })
    if ($AgentPolicies.Count -eq 0 -and $Untyped.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: no policy was identified as an agent identity lifecycle policy, but $($Untyped.Count) lifecycle polic(ies) returned no @odata.type, so their type couldn't be read."
        )
        return $null
    }
    if ($AgentPolicies.Count -eq 0) {
        Add-MtTestResultDetail -Severity 'High' -Result (
            "No agent identity lifecycle policy was found ($($Policies.Count) lifecycle polic(ies) of other types). " +
            'Agent identities are never checked for reconfirmation, sponsors or inactivity. Enable the default inactivity ' +
            'policy, or create a policy, under ID Governance > Lifecycle Workflows > Lifecycle Policies > Agent ID.'
        )
        return $false
    }

    # A live run (Dec 18, 2026) showed the list leaves out rules and policySource, while a GET of one policy
    # returns both. Read each policy that's missing either on its own; if that read fails, keep the listed copy.
    $AgentPolicies = @(foreach ($Policy in $AgentPolicies) {
            if ($null -ne $Policy.rules -and -not [string]::IsNullOrWhiteSpace([string]$Policy.policySource)) { $Policy; continue }
            try {
                Write-Verbose "Reading lifecycle policy $($Policy.id) on its own for its rules and source."
                $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "identityGovernance/lifecycleWorkflows/lifecyclePolicies/$($Policy.id)"
                if ($null -ne $Detail -and @($Detail).Count -eq 1) { $Detail } else { $Policy }
            } catch {
                Write-Verbose "Couldn't read lifecycle policy $($Policy.id) on its own: $($_.Exception.Message)"
                $Policy
            }
        })

    $Rows = foreach ($Policy in $AgentPolicies) {
        $ScopeType = ([string]$Policy.scope.'@odata.type') -replace '^#?(microsoft\.graph\.)?(identityGovernance\.)?', ''
        $Breadth, $ScopeText = switch ($ScopeType) {
            '' { 'All', 'All agent identities' }
            'allExcludingSpecificObjectsSubjectSet' { 'All', 'All except selected agent identities' }
            'allExcludingGroupsSubjectSet' { 'All', 'All except members of selected groups' }
            'allExcludingAgentBuilderPlatformsSubjectSet' { 'All', "All except agents built in: $([string]$Policy.scope.excludedAgentBuilderPlatforms)" }
            'selectedObjectsSubjectSet' { 'Some', 'Selected agent identities only' }
            'selectedAgentBuilderPlatformsSubjectSet' { 'Some', "Only agents built in: $([string]$Policy.scope.includedAgentBuilderPlatforms)" }
            default { 'Unknown', "Undocumented scope type: $ScopeType" }
        }
        # rules is a relationship: when it isn't returned, the enabled rule count is unknown. The default policy's
        # inactivity behavior is fixed by Microsoft, so it counts as one enabled rule when no rules come back.
        $RuleList = @($Policy.rules | Where-Object { $null -ne $_ })
        $IsSystemDefault = [string]$Policy.policySource -eq 'systemDefault'
        $EnabledRules = $null
        $RulesText = 'not returned'
        if ($RuleList.Count -eq 0 -and $IsSystemDefault) {
            $EnabledRules = 1
            $RulesText = 'built in (default policy)'
        } elseif ($null -ne $Policy.rules) {
            $EnabledRules = @($RuleList | Where-Object { $_.isEnabled -eq $true }).Count
            $RulesText = [string]$EnabledRules
        }
        $Action = ([string]$Policy.enforcementAction.'@odata.type') -replace '^#?(microsoft\.graph\.)?(identityGovernance\.)?', '' -replace 'EnforcementAction$', ''
        [pscustomobject]@{
            Name         = if ([string]::IsNullOrWhiteSpace([string]$Policy.displayName)) { "(unnamed) $([string]$Policy.id)" } else { [string]$Policy.displayName }
            Source       = [string]$Policy.policySource
            IsEnabled    = ($Policy.isEnabled -eq $true)
            Breadth      = $Breadth
            Scope        = $ScopeText
            EnabledRules = $EnabledRules
            Rules        = $RulesText
            Action       = if ($Action) { $Action } else { 'not returned' }
        }
    }
    $Rows = @($Rows)
    $Enabled = @($Rows | Where-Object { $_.IsEnabled })
    $Table = $Rows | Sort-Object Name | Select-Object @{ n = 'Policy'; e = { $_.Name } }, @{ n = 'Source'; e = { $_.Source } },
        @{ n = 'Enabled'; e = { if ($_.IsEnabled) { 'Yes' } else { 'No' } } }, @{ n = 'Scope'; e = { $_.Scope } },
        @{ n = 'Enabled rules'; e = { $_.Rules } }, @{ n = 'Action'; e = { $_.Action } } |
        ConvertTo-AIGovMarkdownTable -Property @('Policy', 'Source', 'Enabled', 'Scope', 'Enabled rules', 'Action')

    if ($Enabled.Count -eq 0) {
        $Result = @(
            "None of the $($Rows.Count) agent identity lifecycle polic(ies) is enabled, so no agent identity is checked for reconfirmation, sponsors or inactivity. Enable at least one, scoped to all agent identities."
            $Table
        ) -join "`n`n"
        Add-MtTestResultDetail -Result $Result -Severity 'High'
        return $false
    }

    $Effective = @($Enabled | Where-Object { $_.Breadth -eq 'All' -and $_.EnabledRules -gt 0 })
    if ($Effective.Count -gt 0) {
        $Result = @(
            "Well done. $($Effective.Count) enabled agent identity lifecycle polic(ies) cover all agent identities and have at least one enabled rule. Review the exclusions shown in the scope."
            $Table
        ) -join "`n`n"
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    $Unjudged = @($Enabled | Where-Object { ($_.Breadth -eq 'Unknown' -and $_.EnabledRules -ne 0) -or ($_.Breadth -eq 'All' -and $null -eq $_.EnabledRules) })
    if ($Unjudged.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: no enabled agent identity lifecycle policy was confirmed to cover all agent identities with an enabled rule, but " +
            "$($Unjudged.Count) enabled polic(ies) couldn't be judged because the rules weren't returned or the scope type isn't documented: " +
            (($Unjudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.Name }) -join ', ') + '.'
        )
        return $null
    }

    $Result = @(
        "Found $($Enabled.Count) enabled agent identity lifecycle polic(ies), but none covers all agent identities with an enabled rule. Agent identities outside the selected scope, or covered only by a policy with no enabled rule, are never checked. Widen the scope to all agent identities (with exclusions if needed) and enable at least one rule."
        $Table
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
