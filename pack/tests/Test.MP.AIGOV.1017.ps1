function Test-MPAIGOV1017 {
    <#
    .SYNOPSIS
    Finds a tenant where no enabled Conditional Access policy targets agent identities.
    .DESCRIPTION
    Reads GET /identity/conditionalAccess/policies (graph-rest-beta -- the agent-identity targeting
    properties below do not exist on the v1.0 conditionalAccessClientApplications or
    conditionalAccessConditionSet resources, confirmed by comparing the beta and v1.0 schema
    reference pages). A policy "targets agent identities" when its
    conditions.clientApplications.includeAgentIdServicePrincipals lists at least one value, its
    conditions.clientApplications.agentIdServicePrincipalFilter is set, or its
    conditions.agentIdRiskLevels names a risk level -- the exact property names from "Target agent
    identities in Microsoft Entra Conditional Access policies" and the conditionalAccessConditionSet
    / conditionalAccessClientApplications beta schema references.

    Two independent gap conditions, reported in one result table: (a) no *enabled* policy targets
    agent identities at all; (b) agent-targeting policies exist, but every one of them has state
    'disabled' or 'enabledForReportingButNotEnforced' (report-only), so none is actually enforced.
    A third, narrower outcome is Partial coverage: at least one enabled policy targets agent
    identities, but no enabled policy covers all of them. Full coverage needs
    includeAgentIdServicePrincipals 'All' (the portal's "All agent identities" option, used by
    Microsoft's own templates), no include-mode agentIdServicePrincipalFilter and no
    agentIdRiskLevels condition, plus target resources All with nothing excluded. An ID list, an
    include filter, a risk condition or a narrower resource scope is partial. One full-coverage policy drives a pass regardless of other partial policies.

    This intentionally does not duplicate MT.1181 (Maester's own "Conditional Access policy is
    present that blocks high agent risk sign-ins"), confirmed by reading its source
    (Test-MtCaAgentRiskBlockPolicy.ps1): MT.1181 checks the narrow case of
    conditions.agentIdRiskLevels containing 'high' AND grantControls.builtInControls containing
    'block' on an enabled policy. This test is broader and upstream of that one -- it flags a
    tenant with no agent-identity-targeting Conditional Access coverage at all, regardless of
    control type, so a tenant that already has MT.1181 passing will also pass condition (a) here
    (since a block-on-high-risk policy also targets agent identities via agentIdRiskLevels), but a
    tenant that targets agent identities only with a non-block control, or only in report-only mode,
    is still flagged here even though it is out of MT.1181's narrower scope.
    .EXAMPLE
    Test-MPAIGOV1017
    .LINK
    https://learn.microsoft.com/entra/identity/conditional-access/howto-target-agent-identities
    .LINK
    https://learn.microsoft.com/entra/agent-id/disable-agent-identities
    .LINK
    https://learn.microsoft.com/graph/api/resources/conditionalaccessconditionset?view=graph-rest-beta
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1017',
        Title        = 'Conditional Access should cover agent identities',
        Product      = 'entra',
        Feature      = 'conditional-access',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-2(12)',
        Permission   = 'Graph:Application:Policy.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading Conditional Access policies for agent identity targeting.'
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'identity/conditionalAccess/policies' `
                -Select @('id', 'displayName', 'state', 'conditions')
        )
    } catch {
        $ErrorRecord = $_
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read Conditional Access policies (403). Confirm the Policy.Read.All " +
                'permission before re-running this check.'
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    Write-Verbose "Found $($Policies.Count) Conditional Access policy(ies) in the tenant."

    $AgentTargeting = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($Policy in $Policies) {
        $ClientApps = $Policy.conditions.clientApplications
        # Test the values, not a wrapped count: @($null).Count is 1, so wrapping a missing or null
        # property counted every ordinary user policy as agent targeting.
        $IncludedIds = @($ClientApps.includeAgentIdServicePrincipals | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $ExcludedIds = @($ClientApps.excludeAgentIdServicePrincipals | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        # 'All' is how the portal's "All agent identities" option is stored; it covers future agents too.
        $IncludesAllAgents = $IncludedIds -contains 'All'
        $HasAgentIdFilter = -not [string]::IsNullOrWhiteSpace([string]$ClientApps.agentIdServicePrincipalFilter.rule)
        # agentIdRiskLevels is a flags string (for example 'high' or 'medium,high'), not an array.
        $RiskLevels = @($Policy.conditions.agentIdRiskLevels | ForEach-Object { [string]$_ -split ',' } |
            ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notin @('none', 'unknownFutureValue') })
        $HasAgentRiskCondition = $RiskLevels.Count -gt 0

        if (-not ($IncludedIds.Count -gt 0 -or $HasAgentIdFilter -or $HasAgentRiskCondition)) { continue }

        # Why this policy doesn't cover every current and future agent identity. An exclude-mode filter
        # on top of 'All' is an exclusion; every other filter or a risk condition narrows the policy.
        $ExcludesByFilter = $HasAgentIdFilter -and [string]$ClientApps.agentIdServicePrincipalFilter.mode -eq 'exclude'
        $Gaps = @(
            if (-not $IncludesAllAgents) { 'not All agent identities' }
            if ($HasAgentIdFilter -and -not $ExcludesByFilter) { 'include filter: only matching agents' }
            if ($HasAgentRiskCondition) { 'risk condition: only risky agents' }
        )
        # Target resources: only 'All' (All resources) with nothing excluded covers everything an agent can call.
        $Apps = $Policy.conditions.applications
        $IncludedApps = @($Apps.includeApplications | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $ExcludedApps = @($Apps.excludeApplications | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $Gaps = @(
            $Gaps
            if ($IncludedApps -notcontains 'All') {
                $Scope = if ($IncludedApps.Count -gt 0) { $IncludedApps -join ', ' } else { 'none listed' }
                "target resources aren't All resources ($Scope)"
            }
            if ($ExcludedApps.Count -gt 0) { "excluded resources: $($ExcludedApps -join ', ')" }
            if (-not [string]::IsNullOrWhiteSpace([string]$Apps.applicationFilter.rule)) { 'resource filter' }
        )

        $AgentTargeting.Add([pscustomobject]@{
            PolicyId        = [string]$Policy.id
            DisplayName     = [string]$Policy.displayName
            State           = [string]$Policy.state
            IsEnabled       = ([string]$Policy.state -eq 'enabled')
            IsFull          = ($Gaps.Count -eq 0)
            Gaps            = $Gaps -join '; '
            IncludedIdCount = if ($IncludesAllAgents) { 'All' } else { $IncludedIds.Count }
            Excluded        = @(
                if ($ExcludedIds.Count -gt 0) { "$($ExcludedIds.Count) listed" }
                if ($ExcludesByFilter) { 'by filter' }
            ) -join ', '
        })
    }

    $EnabledAgentTargeting = @($AgentTargeting | Where-Object { $_.IsEnabled })
    $EnabledFullTargeting = @($EnabledAgentTargeting | Where-Object { $_.IsFull })
    $EnabledPartialTargeting = @($EnabledAgentTargeting | Where-Object { -not $_.IsFull })

    if ($EnabledFullTargeting.Count -gt 0) {
        $Result = "Well done. $($EnabledFullTargeting.Count) enabled Conditional Access policy(ies) " +
            'target All agent identities and All resources with no include filter or risk condition, which covers ' +
            "current and future agent identities (checked $($Policies.Count) polic(ies) total)."
        if ($EnabledPartialTargeting.Count -gt 0) {
            $Result += " $($EnabledPartialTargeting.Count) additional enabled polic(ies) cover only some agents or resources."
        }
        $WithExclusions = @($EnabledFullTargeting | Where-Object { $_.Excluded })
        if ($WithExclusions.Count -gt 0) {
            $Result += "`n`n$($WithExclusions.Count) of these polic(ies) exclude agent identities. Review that " +
                'each exclusion is still needed:'
            $Result += "`n`n| Policy ID | Display name | Excluded agent identities |"
            $Result += "`n| --- | --- | --- |"
            foreach ($Item in $WithExclusions) {
                $Name = [string]$Item.DisplayName
                if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
                $Name = [System.Net.WebUtility]::HtmlEncode($Name) -replace '\|', '&#124;'
                $Name = $Name -replace "`r?`n", ' '
                $Result += "`n| $($Item.PolicyId) | $Name | $($Item.Excluded) |"
            }
        }
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    if ($EnabledPartialTargeting.Count -gt 0) {
        $Result = "Found $($EnabledPartialTargeting.Count) enabled Conditional Access policy(ies) " +
            'that target agent identities, but none covers all agent identities and all resources. Partial ' +
            'coverage: some agents or some resources are not covered.'
        $Result += "`n`n| Policy ID | Display name | Agent identity ID(s) listed | Why partial |"
        $Result += "`n| --- | --- | --- | --- |"
        foreach ($Item in $EnabledPartialTargeting) {
            $Name = [string]$Item.DisplayName
            if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
            $Name = [System.Net.WebUtility]::HtmlEncode($Name) -replace '\|', '&#124;'
            $Name = $Name -replace "`r?`n", ' '
            $Result += "`n| $($Item.PolicyId) | $Name | $($Item.IncludedIdCount) | $($Item.Gaps) |"
        }
        Add-MtTestResultDetail -Result $Result -Severity 'Medium'
        return $false
    }

    if ($AgentTargeting.Count -eq 0) {
        $Result = 'No Conditional Access policy targets agent identities ' +
            "(checked $($Policies.Count) polic(ies) total). Gap: no enabled policy targets agent " +
            'identities at all.'
        Add-MtTestResultDetail -Result $Result -Severity 'High'
        return $false
    }

    $Result = "Found $($AgentTargeting.Count) Conditional Access policy(ies) that target agent " +
        'identities, but none is enabled. Gap: agent-targeting policies exist, but every one is ' +
        'report-only or off.'
    $Result += "`n`n| Policy ID | Display name | State |"
    $Result += "`n| --- | --- | --- |"
    foreach ($Item in $AgentTargeting) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = [System.Net.WebUtility]::HtmlEncode($Name) -replace '\|', '&#124;'
        $Name = $Name -replace "`r?`n", ' '
        $Result += "`n| $($Item.PolicyId) | $Name | $($Item.State) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'High'
    return $false
}
