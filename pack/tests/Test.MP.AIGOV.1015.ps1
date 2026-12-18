function Test-MPAIGOV1015 {
    <#
    .SYNOPSIS
    Finds groups where a spending policy's per-user cap has no effect because another policy also applies.
    .DESCRIPTION
    Microsoft documents that when a user is in more than one spending policy for the same service, the
    user is assigned one policy: the highest per-user limit, then the largest overall policy limit, then
    the most recently created. A policy with no per-user limit is compared by its overall policy limit.
    Settings from the other policies aren't combined, so their lower caps do nothing for that user.

    This test reads every enabled spendingPolicy (beta Cost Management API) and its serviceSettings, and
    the assignedGroups of each selectedGroupsSpendingPolicy. An enabled allUsersSpendingPolicy applies to
    every group as well. When two or more group-scoped policies govern the same service, it also reads
    the transitive user members of their groups (GroupMember.Read.All), so a person in two different
    groups is compared too. For each audience and service covered by two or more policies it reports:
      - High:   a policy's cap is overridden by a policy with no per-user limit and no overall limit.
      - Medium: a policy's cap is overridden by a policy with a higher value.
      - Low:    two or more group-scoped policies with the same value (redundant overlap), or values that
                can't be compared (missing limit or different units).
    A group-scoped policy that is more permissive than an all-users base policy is the normal tiering
    pattern and is not reported. Policies for different services aren't compared. A policy whose services
    or groups can't be read, or that returns no enabled service, or a group whose members can't be read,
    leaves the check partial: it never passes.

    Only the two documented identity-based types are compared. An enabled policy whose @odata.type the API
    doesn't document (possibly a Copilot Studio resource-based policy) isn't counted as covering any user. It
    is listed as not judged; when such policies are the only enabled ones, the check skips as partial.
    Microsoft documents that a resource-based policy takes precedence over a user's identity-based policy
    for that agent or environment.
    .EXAMPLE
    Test-MPAIGOV1015
    .LINK
    https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#understand-how-user-or-identity-based-spending-policies-apply-to-users
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1015',
        Title        = 'Spending policy cap should not be overridden by a more permissive overlapping policy',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Permission   = ('Graph:Scope:CopilotCostManagement-Policy.Read.All', 'Graph:Scope:CopilotCostManagement-Assignment.Read.All', 'Graph:Scope:GroupMember.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading Copilot spending policies.'
        $AllPolicies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status', 'periodLimit', 'perUserLimit', 'createdDateTime')
        )
    } catch {
        $ErrorRecord = $_
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovCostManagementSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    $Enabled = @($AllPolicies | Where-Object { [string]$_.status -eq 'enabled' })
    $AllUsersPolicies = @($Enabled | Where-Object { [string]$_.'@odata.type' -match '(?i)allUsersSpendingPolicy$' })
    $GroupPolicies = @($Enabled | Where-Object { [string]$_.'@odata.type' -match '(?i)selectedGroupsSpendingPolicy$' })
    # Other types aren't identity-based policies Learn documents, so they cover no user here.
    $NotJudged = @($Enabled | ForEach-Object { (Get-AIGovSpendingPolicyKind -Policy $_).Label } | Where-Object { $_ })
    $Documented = $AllUsersPolicies.Count + $GroupPolicies.Count

    # Services each policy governs. Learn says at least one service must stay enabled, so none returned
    # means the policy wasn't read in full.
    $PolicyServices = @{}
    $FailedPolicyCount = 0
    $FailedGroupPolicyCount = 0
    foreach ($Policy in @($AllUsersPolicies) + @($GroupPolicies)) {
        try {
            $Services = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/serviceSettings" |
                    Where-Object { [string]$_.state -eq 'enabled' -and $_.serviceId } | ForEach-Object { [string]$_.serviceId }
            )
            if ($Services.Count -eq 0) { throw 'No enabled service setting was returned.' }
            $PolicyServices[[string]$Policy.id] = $Services
        } catch {
            Write-Verbose "Couldn't read serviceSettings for spending policy $($Policy.id): $($_.Exception.Message)"
            $FailedPolicyCount++
            if ($Policy -in $GroupPolicies) { $FailedGroupPolicyCount++ }
        }
    }

    # Audience key -> list of applicable policies. 'All users' is its own audience so that two
    # enabled all-users policies are compared with each other too.
    $Audiences = @{}
    $PolicyGroups = @{}
    foreach ($Policy in $GroupPolicies) {
        if (-not $PolicyServices.ContainsKey([string]$Policy.id)) { continue }
        try {
            # Learn says assignedGroups supports no OData parameters. -Select with two or more fields
            # was seen to work live; it is undocumented behaviour.
            $AssignedGroups = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' `
                    -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups" `
                    -Select @('id', 'displayName')
            )
        } catch {
            Write-Verbose "Couldn't read assignedGroups for spending policy $($Policy.id): $($_.Exception.Message)"
            $FailedPolicyCount++
            $FailedGroupPolicyCount++
            continue
        }
        $PolicyGroups[[string]$Policy.id] = @($AssignedGroups | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.id) })
        foreach ($Group in $AssignedGroups) {
            if ([string]::IsNullOrWhiteSpace([string]$Group.id)) { continue }
            Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key ([string]$Group.id) -DisplayName ([string]$Group.displayName) -Policy $Policy -Services $PolicyServices[[string]$Policy.id] -IsGroupScoped
        }
    }

    if ($GroupPolicies.Count -gt 0 -and $FailedGroupPolicyCount -eq $GroupPolicies.Count) {
        Add-MtTestResultDetail -SkippedBecause Error -Result (
            "Couldn't read the services and assigned groups for any of the $($GroupPolicies.Count) group-scoped spending " +
            'policies, so overlap couldn''t be evaluated. See verbose output for details.'
        )
        return $null
    }

    # People can be in two policies through two different groups. Read members only for policies that
    # share a service with another group-scoped policy.
    $Shared = @($GroupPolicies | Where-Object {
            $Id = [string]$_.id
            $PolicyGroups.ContainsKey($Id) -and @($PolicyGroups.Keys | Where-Object {
                    $_ -ne $Id -and @($PolicyServices[$_] | Where-Object { $PolicyServices[$Id] -contains $_ }).Count -gt 0
                }).Count -gt 0
        })
    $MemberCache = @{}
    $UnreadGroups = [System.Collections.Generic.HashSet[string]]::new()
    $UserPolicies = @{}
    $UserGroups = @{}
    foreach ($Policy in $Shared) {
        foreach ($Group in $PolicyGroups[[string]$Policy.id]) {
            $GroupId = [string]$Group.id
            if (-not $MemberCache.ContainsKey($GroupId)) {
                try {
                    $MemberCache[$GroupId] = @(
                        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$GroupId/transitiveMembers/microsoft.graph.user" -Select @('id') |
                            Where-Object { $_.id } | ForEach-Object { [string]$_.id }
                    )
                } catch {
                    # A deleted group has no members (MP.AIGOV.1025 reports it).
                    if (-not (Test-AIGovNotFoundError -ErrorRecord $_)) {
                        Write-Verbose "Couldn't read members of group $GroupId`: $($_.Exception.Message)"
                        [void]$UnreadGroups.Add($GroupId)
                    }
                    $MemberCache[$GroupId] = @()
                }
            }
            foreach ($UserId in $MemberCache[$GroupId]) {
                if (-not $UserPolicies.ContainsKey($UserId)) {
                    $UserPolicies[$UserId] = [System.Collections.Generic.SortedSet[string]]::new()
                    $UserGroups[$UserId] = [System.Collections.Generic.HashSet[string]]::new()
                }
                [void]$UserPolicies[$UserId].Add([string]$Policy.id)
                [void]$UserGroups[$UserId].Add([string]$Group.displayName)
            }
        }
    }

    # One audience per distinct combination of policies, unless one group already has exactly that set.
    $GroupSets = @{}
    foreach ($Audience in $Audiences.Values) { $GroupSets[(@($Audience.Policies.Id | Sort-Object) -join '|')] = $true }
    $Combinations = @{}
    foreach ($UserId in $UserPolicies.Keys) {
        if ($UserPolicies[$UserId].Count -lt 2) { continue }
        $SetKey = @($UserPolicies[$UserId] | Sort-Object) -join '|'
        if ($GroupSets.ContainsKey($SetKey)) { continue }
        if (-not $Combinations.ContainsKey($SetKey)) {
            $Combinations[$SetKey] = @{ Ids = @($UserPolicies[$UserId]); Users = 0; Groups = [System.Collections.Generic.HashSet[string]]::new() }
        }
        $Combinations[$SetKey].Users++
        $Combinations[$SetKey].Groups.UnionWith($UserGroups[$UserId])
    }
    foreach ($SetKey in $Combinations.Keys) {
        $Combination = $Combinations[$SetKey]
        $Label = "$($Combination.Users) user(s) in $((@($Combination.Groups) | Sort-Object) -join ' + ')"
        foreach ($Policy in @($Shared | Where-Object { $Combination.Ids -contains [string]$_.id })) {
            Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key "members:$SetKey" -DisplayName $Label -Policy $Policy -Services $PolicyServices[[string]$Policy.id] -IsGroupScoped
        }
    }

    # An all-users policy applies to every group that has its own policy, and to the 'All users' audience.
    $GroupKeys = @($Audiences.Keys)
    foreach ($Policy in $AllUsersPolicies) {
        if (-not $PolicyServices.ContainsKey([string]$Policy.id)) { continue }
        $Services = $PolicyServices[[string]$Policy.id]
        foreach ($Key in $GroupKeys) {
            Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key $Key -DisplayName ([string]$Audiences[$Key].DisplayName) -Policy $Policy -Services $Services
        }
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'All users' -DisplayName 'All users' -Policy $Policy -Services $Services
    }

    # An unlimited value sorts above any number.
    $Rank = { param($Limit) if ($Limit.Unlimited) { [double]::PositiveInfinity } elseif ($Limit.Known) { $Limit.Value } else { -1 } }

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($Audience in $Audiences.Values) {
        # Policies are only compared for a service they share. Services with the same set of policies
        # are evaluated once.
        $Sets = @{}
        foreach ($Service in @($Audience.Policies | ForEach-Object { $_.Services } | Sort-Object -Unique)) {
            $ForService = @($Audience.Policies | Where-Object { $_.Services -contains $Service })
            if ($ForService.Count -lt 2) { continue }
            $SetKey = ($ForService.Id | Sort-Object) -join '|'
            if (-not $Sets.ContainsKey($SetKey)) {
                $Sets[$SetKey] = @{ Policies = $ForService; Services = [System.Collections.Generic.List[string]]::new() }
            }
            $Sets[$SetKey].Services.Add($Service)
        }

        foreach ($Set in $Sets.Values) {
            $Applicable = @($Set.Policies)
            $Row = @{
                Audience = $Audience.DisplayName; AudienceId = $Audience.Key; Services = $Set.Services -join ', '
                Policies = ($Applicable | ForEach-Object { "$($_.Name) ($($_.Effective.Text))" }) -join '; '
            }

            $Unknown = @($Applicable | Where-Object { -not $_.Effective.Known })
            $Units = @($Applicable | Where-Object { $_.Effective.Known -and -not $_.Effective.Unlimited } |
                ForEach-Object { $_.Effective.Unit } | Sort-Object -Unique)
            if ($Unknown.Count -gt 0 -or $Units.Count -gt 1) {
                $Findings.Add([pscustomobject]($Row + @{
                    Severity = 'Low'; Effective = 'Cannot determine'; Overridden = '-'
                    Reason = 'A limit is missing, unreadable, or in a different unit, so the policy that applies cannot be worked out.'
                }))
                continue
            }

            # Documented order: highest per-user value, then largest policy limit, then newest.
            $Ordered = @($Applicable | Sort-Object -Descending -Property @{ Expression = { & $Rank $_.Effective } },
                @{ Expression = { & $Rank $_.Period } }, @{ Expression = { $_.Created } })
            $Winner = $Ordered[0]
            $Max = & $Rank $Winner.Effective
            $Losers = @($Ordered | Where-Object { (& $Rank $_.Effective) -lt $Max })
            $EffectiveText = "$($Winner.Effective.Text) (from $($Winner.Name))"

            if ($Losers.Count -gt 0) {
                # A group-scoped policy winning over an all-users base policy is normal tiering.
                $WinnerIsGroupTier = @($Ordered | Where-Object { $_.IsGroupScoped -and (& $Rank $_.Effective) -eq $Max }).Count -gt 0
                $LosersAreBaseOnly = @($Losers | Where-Object { $_.IsGroupScoped }).Count -eq 0
                if ($WinnerIsGroupTier -and $LosersAreBaseOnly) { continue }

                $Findings.Add([pscustomobject]($Row + @{
                    Severity = if ($Winner.Effective.Unlimited) { 'High' } else { 'Medium' }
                    Effective = $EffectiveText
                    Overridden = ($Losers | ForEach-Object { "$($_.Name) ($($_.Effective.Text))" }) -join '; '
                    Reason = 'The policy with the highest per-user value applies, so the lower cap has no effect for this audience.'
                }))
                continue
            }

            # Same value everywhere. Only report when two or more group-scoped policies overlap.
            if (@($Applicable | Where-Object { $_.IsGroupScoped }).Count -ge 2) {
                $Findings.Add([pscustomobject]($Row + @{
                    Severity = 'Low'; Effective = $EffectiveText; Overridden = '-'
                    Reason = 'Redundant overlap: more than one policy has the same value. Only the one applied takes effect (largest policy limit, then newest).'
                }))
            }
        }
    }

    $FailedText = ''
    if ($FailedPolicyCount -gt 0) {
        $FailedText = " $FailedPolicyCount spending policy(ies) could not be read and are not reflected in this result."
    }
    if ($UnreadGroups.Count -gt 0) {
        $FailedText += " The members of $($UnreadGroups.Count) group(s) could not be read (GroupMember.Read.All), so overlaps between groups may be missing."
    }
    if ($NotJudged.Count -gt 0) {
        $FailedText += " $($NotJudged.Count) enabled policy(ies) weren't compared and cover no user here: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }

    if ($Findings.Count -eq 0 -and ($FailedPolicyCount -gt 0 -or $UnreadGroups.Count -gt 0 -or ($NotJudged.Count -gt 0 -and $Documented -eq 0))) {
        # A check never passes on data it couldn't read, or on policies it couldn't judge when that's all there is.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ("Partial check: no overlap was found in what could be read.$FailedText")
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. No enabled spending policy has a per-user cap overridden by another policy for the same " +
            "service ($Documented enabled policy(ies), $($Audiences.Count) audience(s) checked).$FailedText"
        )
        return $true
    }

    $Ordered = @($Findings | Sort-Object @{ Expression = { @{ High = 0; Medium = 1; Low = 2 }[$_.Severity] } }, Audience)
    $Highest = $Ordered[0].Severity

    $Result = "Found $($Findings.Count) audience(s) where overlapping spending policies change or obscure the effective per-user limit. " +
        "When a user is in more than one policy for a service, only one applies.$FailedText"
    $Result += "`n`n| Audience | Severity | Services | Effective per-user limit | Overridden policies | All applicable policies | Why |"
    $Result += "`n| --- | --- | --- | --- | --- | --- | --- |"
    foreach ($Item in $Ordered) {
        $Name = if ([string]::IsNullOrWhiteSpace($Item.Audience)) { $Item.AudienceId } elseif ($Item.AudienceId -like 'members:*') { $Item.Audience } else { "$($Item.Audience) ($($Item.AudienceId))" }
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Name) | $($Item.Severity) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Services) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Effective) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Overridden) | " +
            "$(ConvertTo-AIGovMarkdownCell -Text $Item.Policies) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Reason) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity $Highest
    return $false
}
