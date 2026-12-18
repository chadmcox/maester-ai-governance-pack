function Test-MPAIGOV1027 {
    <#
    .SYNOPSIS
    Finds groups behind enabled Copilot spending policies that aren't plain, populated security groups.
    .DESCRIPTION
    For every group linked to an enabled selectedGroupsSpendingPolicy, applies the group rules from
    chadmcox/Copilot "Billing Health Check":
      - Medium: Microsoft 365 group (groupTypes contains Unified) or not security-enabled. Microsoft
                documents security groups as the way to scope users to a spending policy.
      - Medium: has nested groups. Microsoft doesn't document whether spending policies count nested members.
      - Low:    has no members.
      - Info:   dynamic group (groupTypes contains DynamicMembership). Fine for broad audiences; spend tiers
                are better managed with access packages so membership is requested and reviewed.
    Owners and descriptions are MP.AIGOV.1014; a linked group that no longer exists is MP.AIGOV.1025.
    Only group-scoped policies have groups. An enabled policy whose @odata.type the API doesn't document
    (possibly a Copilot Studio resource-based policy) isn't judged and is listed; when such policies are the
    only enabled ones, the check skips as partial instead of passing.
    .EXAMPLE
    Test-MPAIGOV1027
    .LINK
    https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#add-identity-based-spending-policy
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1027',
        Title        = 'Group behind a spending policy should be a populated security group without nesting',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Group',
        Permission   = ('Graph:Scope:CopilotCostManagement-Assignment.Read.All', 'Graph:Scope:Group.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading enabled, group-scoped Copilot spending policies.'
        $Enabled = @(@(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status')
        ) | Where-Object { $_ -and [string]$_.status -eq 'enabled' })
        $Policies = @($Enabled | Where-Object { [string]$_.'@odata.type' -match '(?i)selectedGroupsSpendingPolicy$' })
        $NotJudged = @($Enabled | ForEach-Object { (Get-AIGovSpendingPolicyKind -Policy $_).Label } | Where-Object { $_ })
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

    $Unread = [System.Collections.Generic.List[string]]::new()
    $GroupPolicies = @{}
    foreach ($Policy in @($Policies)) {
        try {
            # Confirmed live: $select=id alone on this beta navigation property 404s; asking for a
            # second property (here displayName) works. Keep at least two fields in -Select.
            $Assigned = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' `
                    -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups" `
                    -Select @('id', 'displayName')
            )
        } catch {
            Write-Verbose "Couldn't read assignedGroups for spending policy $($Policy.id): $($_.Exception.Message)"
            $Unread.Add([string]$Policy.displayName)
            continue
        }
        foreach ($Group in $Assigned) {
            $Id = [string]$Group.id
            if ([string]::IsNullOrWhiteSpace($Id)) { continue }
            if (-not $GroupPolicies.ContainsKey($Id)) { $GroupPolicies[$Id] = [System.Collections.Generic.List[string]]::new() }
            $GroupPolicies[$Id].Add([string]$Policy.displayName)
        }
    }

    $NotJudgedText = ''
    if ($NotJudged.Count -gt 0) {
        $NotJudgedText = " $($NotJudged.Count) enabled spending policy(ies) have no documented groups: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }

    if ($GroupPolicies.Count -eq 0) {
        if ($Unread.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Error -Result "Couldn't read the assigned groups for any enabled group-scoped spending policy."
            return $null
        }
        if ($NotJudged.Count -gt 0 -and $NotJudged.Count -eq $Enabled.Count) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no group-scoped spending policy was found, and the only enabled policies weren't judged.$NotJudgedText"
            return $null
        }
        Add-MtTestResultDetail -Result "Well done. No enabled, group-scoped Copilot spending policies were found in the tenant.$NotJudgedText"
        return $true
    }

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $CheckedCount = 0
    foreach ($Id in $GroupPolicies.Keys) {
        $PolicyText = ($GroupPolicies[$Id] | Sort-Object -Unique) -join ', '
        try {
            $Group = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$Id" -Select @('id', 'displayName', 'groupTypes', 'securityEnabled')
            $Nested = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$Id/members/microsoft.graph.group" -Select @('id', 'displayName'))
            # -DisablePaging returns the response body ({ value, @odata.nextLink }), not the members.
            $MemberPage = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$Id/members" -Select @('id') `
                -QueryParameters @{ '$top' = 1 } -DisablePaging
        } catch {
            if (-not (Test-AIGovNotFoundError -ErrorRecord $_)) {
                Write-Verbose "Couldn't read group $Id`: $($_.Exception.Message)"
                $Unread.Add("group $Id")
            }
            # A group that no longer exists is reported by MP.AIGOV.1025.
            continue
        }

        $Members = @($MemberPage.value | Where-Object { $_ })
        # No 'value' property, or an empty page that says there is more, doesn't prove the group is empty.
        if ($null -eq $MemberPage.value -or ($Members.Count -eq 0 -and $MemberPage.'@odata.nextLink')) {
            $Unread.Add("members of group $Id")
            $MembershipUnknown = $true
        } else {
            $MembershipUnknown = $false
        }
        $CheckedCount++

        $Name = if ([string]::IsNullOrWhiteSpace([string]$Group.displayName)) { $Id } else { "$($Group.displayName) ($Id)" }
        $Types = @($Group.groupTypes | ForEach-Object { [string]$_ })

        if ($Types -contains 'Unified' -or -not [bool]$Group.securityEnabled) {
            $Kind = if ($Types -contains 'Unified') { 'Microsoft 365 group' } else { 'Not security-enabled' }
            $Findings.Add([pscustomobject]@{ Group = $Name; Policies = $PolicyText; Severity = 'Medium'; Check = $Kind; Fix = 'Use a security group.' })
        }
        $Nested = @($Nested | Where-Object { $_ -and -not [string]::IsNullOrWhiteSpace([string]$_.id) })
        if ($Nested.Count -gt 0) {
            $NestedNames = ($Nested | ForEach-Object { if ($_.displayName) { [string]$_.displayName } else { [string]$_.id } }) -join ', '
            $Findings.Add([pscustomobject]@{
                Group = $Name; Policies = $PolicyText; Severity = 'Medium'; Check = "Has nested groups: $NestedNames"
                Fix = "Add people directly; Microsoft doesn't document whether spending policies count nested members."
            })
        }
        if (-not $MembershipUnknown -and $Members.Count -eq 0) {
            $Findings.Add([pscustomobject]@{ Group = $Name; Policies = $PolicyText; Severity = 'Low'; Check = 'Group is empty'; Fix = 'Retire the policy, or fill the group.' })
        }
        if ($Types -contains 'DynamicMembership') {
            $Findings.Add([pscustomobject]@{
                Group = $Name; Policies = $PolicyText; Severity = 'Info'; Check = 'Dynamic group'
                Fix = 'Fine for broad audiences; for spend tiers, use access packages so membership is requested and reviewed.'
            })
        }
    }

    $UnreadText = ''
    if ($Unread.Count -gt 0) {
        $UnreadText = " $($Unread.Count) item(s) couldn't be read and aren't reflected in this result: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', ')."
    }

    if ($Findings.Count -eq 0 -and $Unread.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: nothing was found in what could be read, but not everything could be read.$UnreadText"
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $CheckedCount group(s) behind enabled spending policies are populated security groups without nesting.$UnreadText$NotJudgedText"
        return $true
    }

    $Rank = @{ High = 0; Medium = 1; Low = 2; Info = 3 }
    $Ordered = @($Findings | Sort-Object @{ Expression = { $Rank[$_.Severity] } }, Group)
    $Result = "Found $($Findings.Count) problem(s) with groups behind enabled spending policies.$UnreadText$NotJudgedText"
    $Result += "`n`n| Group | Policies | Severity | Check | Fix |"
    $Result += "`n| --- | --- | --- | --- | --- |"
    foreach ($Item in $Ordered) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Group) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Policies) | $($Item.Severity) | " +
            "$(ConvertTo-AIGovMarkdownCell -Text $Item.Check) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Fix) |"
    }

    # Info-only findings (dynamic groups) aren't a failure.
    if (-not ($Findings | Where-Object { $_.Severity -ne 'Info' })) {
        Add-MtTestResultDetail -Result $Result -Severity 'Info'
        return $true
    }
    Add-MtTestResultDetail -Result $Result -Severity $Ordered[0].Severity
    return $false
}
