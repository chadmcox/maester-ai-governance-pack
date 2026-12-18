function Test-MPAIGOV1095 {
    <#
    .SYNOPSIS
    Finds Copilot spending policies that nobody uses, or whose period limit is far above what their groups use.
    .DESCRIPTION
    Reads every enabled selectedGroupsSpendingPolicy (beta Cost Management API) and its assignedGroups, then the
    daily group usage report (beta copilot/costManagement/usageReports/groupUsageRecords, one call per completed
    UTC day, following every page) for the last UsageDays days (default 30). For each policy it adds up the
    Copilot Credits its groups used and reports:
      - Low: the groups used no Copilot Credits in the window. Retire the policy, or reach out to its users with
             enablement. Policies created during the window aren't judged yet.
      - Low: the period limit is more than MaxLimitRatio (default 3) times the groups' use, scaled to 30 days.
             A limit far above real use makes budgets hard to read and forecasts meaningless; start at about
             twice expected monthly use and adjust monthly. 0 turns this rule off.
    The group report counts all Copilot Credits the group's members used, not only use under this policy, so a
    group's use is never less than the policy's. Both rules are therefore conservative: a policy is reported
    only when even the larger group figure is zero or far below the limit.

    The report lists only groups with represented usage; a group with none has no row (a keyed read returns
    404 usageDataUnavailable), and Microsoft says that isn't proof of zero use. So a policy is called idle only
    when every one of its groups has rows and they total zero. A policy with a group that has no row in the
    window isn't judged by either rule; it's named, and the check is partial when nothing else is found.

    All-users policies can't be tied to groups and aren't judged; they are counted. Enabled policies whose
    @odata.type the API doesn't document (possibly Copilot Studio resource-based policies) have no documented
    groups and aren't judged; they are listed, and when they are the only enabled policies the check skips
    as partial. A day the report can't
    return, a policy whose groups can't be read, or a report that returns no rows on any day leaves the check
    partial: it never passes on data it couldn't read.
    .PARAMETER UsageDays
    Completed UTC days of group usage to read, 7 to 31.
    .PARAMETER MaxLimitRatio
    How many times the scaled 30-day use a period limit may be before it is reported. 0 turns the rule off.
    .EXAMPLE
    Test-MPAIGOV1095
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/costmanagementgroupusagerecord-list
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/usage-reports-overview
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1095',
        Title        = 'Spending policies should be in use, with limits sized to actual use',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        Permission   = ('Graph:Scope:CopilotCostManagement-Policy.Read.All', 'Graph:Scope:CopilotCostManagement-Assignment.Read.All', 'Graph:Scope:CopilotCostManagement-UserData.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.SpendingUsageDays')]
        [ValidateRange(7, 31)]
        [int] $UsageDays = 30,

        [MaesterParameter(Setting = 'AIGOV.MaxLimitToUseRatio')]
        [ValidateRange(0, 1000)]
        [int] $MaxLimitRatio = 3
    )

    try {
        Write-Verbose 'Reading Copilot spending policies.'
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status', 'periodLimit', 'createdDateTime')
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

    $Enabled = @($Policies | Where-Object { [string]$_.status -eq 'enabled' })
    $GroupPolicies = @($Enabled | Where-Object { [string]$_.'@odata.type' -match '(?i)selectedGroupsSpendingPolicy$' })
    $AllUsersCount = @($Enabled | Where-Object { [string]$_.'@odata.type' -match '(?i)allUsersSpendingPolicy$' }).Count
    $NotJudged = @($Enabled | ForEach-Object { (Get-AIGovSpendingPolicyKind -Policy $_).Label } | Where-Object { $_ })
    $NotJudgedText = ''
    if ($NotJudged.Count -gt 0) {
        $NotJudgedText = " $($NotJudged.Count) enabled policy(ies) have no documented groups and weren't judged: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }
    if ($GroupPolicies.Count -eq 0) {
        if ($AllUsersCount -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "No enabled group-scoped spending policy to judge. $AllUsersCount all-users policy(ies) can't be tied to a group's use, so check their use in the Cost management dashboard.$NotJudgedText"
            )
            return $null
        }
        if ($NotJudged.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "Partial check: no enabled group-scoped spending policy to judge.$NotJudgedText Check their use in the Cost management dashboard."
            )
            return $null
        }
        Add-MtTestResultDetail -Result 'Well done. No enabled Copilot spending policies were found in the tenant.'
        return $true
    }

    $Unread = [System.Collections.Generic.List[string]]::new()

    # 1. The groups behind each policy.
    $PolicyGroups = @{}
    foreach ($Policy in $GroupPolicies) {
        try {
            # -Select with two or more fields; a single field returns 404 (see MP.AIGOV.1027).
            $PolicyGroups[[string]$Policy.id] = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' `
                    -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups" `
                    -Select @('id', 'displayName') |
                    Where-Object { $_ -and -not [string]::IsNullOrWhiteSpace([string]$_.id) }
            )
        } catch {
            Write-Verbose "Couldn't read assignedGroups for spending policy $($Policy.id): $($_.Exception.Message)"
            $Unread.Add("$([string]$Policy.displayName) (groups)")
        }
    }

    # 2. Daily group usage for each completed UTC day in the window.
    $Today = [datetime]::UtcNow.Date
    $WindowStart = $Today.AddDays(-$UsageDays)
    $Usage = @{}
    # Groups with at least one readable row. A group with no row is unknown, not zero.
    $Represented = [System.Collections.Generic.HashSet[string]]::new()
    $Units = [System.Collections.Generic.HashSet[string]]::new()
    $DaysRead = 0
    $RowsRead = 0
    for ($Day = 1; $Day -le $UsageDays; $Day++) {
        $Start = $Today.AddDays(-$Day)
        $Query = @{ startDate = $Start.ToString('yyyy-MM-dd'); endDate = $Start.AddDays(1).ToString('yyyy-MM-dd'); '$top' = 100 }
        try {
            $Rows = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/usageReports/groupUsageRecords' `
                    -QueryParameters $Query -Select @('groupId', 'consumedQuantity', 'unit') | Where-Object { $null -ne $_ }
            )
        } catch {
            if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
                Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                    "Couldn't read the Copilot Credit group usage report (403). It needs CopilotCostManagement-UserData.Read.All " +
                    '(or CopilotCostManagement.Read.All).'
                )
                return $null
            }
            Write-Verbose "Couldn't read group usage for $($Query.startDate): $($_.Exception.Message)"
            $Unread.Add("group usage for $($Query.startDate)")
            continue
        }
        $DaysRead++
        foreach ($Row in $Rows) {
            $GroupId = [string]$Row.groupId
            if (-not $GroupId) { continue }
            $RowsRead++
            $Quantity = 0.0
            if (-not [double]::TryParse([string]$Row.consumedQuantity, [System.Globalization.NumberStyles]::Float,
                    [System.Globalization.CultureInfo]::InvariantCulture, [ref]$Quantity)) { continue }
            [void]$Represented.Add($GroupId.ToLowerInvariant())
            if ($Row.unit) { [void]$Units.Add(([string]$Row.unit).ToLowerInvariant()) }
            $Usage[$GroupId.ToLowerInvariant()] = $Quantity + [double]$Usage[$GroupId.ToLowerInvariant()]
        }
    }

    if ($DaysRead -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Error -Result "Couldn't read the Copilot Credit group usage report for any of the last $UsageDays days."
        return $null
    }
    if ($RowsRead -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "The Copilot Credit group usage report returned no rows for the last $UsageDays days, so no use and missing data can't be told apart. " +
            'Check use in the Cost management dashboard, and run the check again once the report has data.'
        )
        return $null
    }
    $WholeWindow = $DaysRead -eq $UsageDays

    # 3. Judge each policy against its groups' use.
    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $NoRows = [System.Collections.Generic.List[string]]::new()
    $New = 0
    foreach ($Policy in $GroupPolicies) {
        $Id = [string]$Policy.id
        if (-not $PolicyGroups.ContainsKey($Id)) { continue }
        $Name = [string]$Policy.displayName
        $Groups = @($PolicyGroups[$Id])
        if ($Groups.Count -eq 0) { continue }   # No group linked: MP.AIGOV.1025 reports it.

        $Created = ConvertTo-AIGovUtcDate -Value $Policy.createdDateTime
        if ($null -ne $Created -and $Created -gt $WindowStart) { $New++; continue }

        # A group missing from the report has no represented usage, which isn't proof of zero use: its use is
        # unknown, so the policy is neither idle nor provably oversized.
        $Missing = @($Groups | Where-Object { -not $Represented.Contains(([string]$_.id).ToLowerInvariant()) })
        if ($Missing.Count -gt 0) { $NoRows.Add($Name); continue }

        $Used = 0.0
        foreach ($Group in $Groups) { $Used += [double]$Usage[([string]$Group.id).ToLowerInvariant()] }
        $GroupText = ($Groups | ForEach-Object { if ($_.displayName) { [string]$_.displayName } else { [string]$_.id } } | Sort-Object) -join ', '
        $Period = Get-AIGovSpendingLimit -Limit $Policy.periodLimit
        $UsedText = [math]::Round($Used, 1).ToString([System.Globalization.CultureInfo]::InvariantCulture)

        if ($Used -le 0) {
            # Use on a day that couldn't be read would change the answer.
            if (-not $WholeWindow) { $Unread.Add("$Name (no use on the days read)"); continue }
            $Findings.Add([pscustomobject]@{
                    Policy = $Name; Groups = $GroupText; Used = '0'; Limit = $Period.Text
                    Issue  = "No Copilot Credit use by its groups in the last $UsageDays days"
                    Fix    = 'Retire the policy, or reach out to its users with enablement.'
                })
            continue
        }

        if ($MaxLimitRatio -le 0 -or -not $Period.Known -or $Period.Unlimited -or $Period.Value -le 0) { continue }
        # Both sides are Copilot Credits; a limit in another unit isn't compared.
        $SameUnit = ([string]$Period.Unit -match '(?i)credit') -and (@($Units | Where-Object { $_ -notmatch 'credit' }).Count -eq 0)
        if (-not $SameUnit) { $Unread.Add("$Name (limit unit $($Period.Unit))"); continue }
        $Monthly = $Used * 30 / $DaysRead
        if ($Period.Value -gt $MaxLimitRatio * $Monthly) {
            $Times = [math]::Round($Period.Value / $Monthly, 1).ToString([System.Globalization.CultureInfo]::InvariantCulture)
            $Findings.Add([pscustomobject]@{
                    Policy = $Name; Groups = $GroupText; Used = $UsedText; Limit = $Period.Text
                    Issue  = "The period limit is $Times times its groups' use, scaled to 30 days"
                    Fix    = 'Resize the limit to about twice expected monthly use, then review it monthly against actual use.'
                })
        }
    }

    $Notes = ''
    if ($New -gt 0) { $Notes += " $New policy(ies) created in the last $UsageDays days weren't judged yet." }
    if ($AllUsersCount -gt 0) { $Notes += " $AllUsersCount all-users policy(ies) can't be tied to a group and weren't judged." }
    $Notes += $NotJudgedText
    $UnreadText = ''
    if ($Unread.Count -gt 0) {
        $UnreadText = " $($Unread.Count) item(s) couldn't be read and aren't reflected in this result: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', ')."
    }
    if ($NoRows.Count -gt 0) {
        $Shown = @($NoRows | Sort-Object | Select-Object -First 10 | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ })
        $More = if ($NoRows.Count -gt $Shown.Count) { " and $($NoRows.Count - $Shown.Count) more" } else { '' }
        $UnreadText += " $($NoRows.Count) policy(ies) weren't judged because at least one of their groups has no row in the group usage report " +
            "for the window. The report leaves out groups with no represented usage, and Microsoft says that isn't proof of zero use; " +
            "check these in the Cost management dashboard: $($Shown -join ', ')$More."
    }
    $Summary = " $($GroupPolicies.Count) group-scoped policy(ies); $DaysRead of $UsageDays days of group usage read."

    if ($Findings.Count -eq 0 -and ($Unread.Count -gt 0 -or $NoRows.Count -gt 0)) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: nothing was found in what could be read, but not everything could be read.$Summary$Notes$UnreadText"
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. Every judged spending policy is in use, and no period limit is more than $MaxLimitRatio times its groups' use.$Summary$Notes"
        return $true
    }

    $Result = "Found $($Findings.Count) spending policy(ies) that are idle or sized far above actual use. Use is the groups' total Copilot Credits in the last $UsageDays days.$Summary$Notes$UnreadText"
    $Result += "`n`n| Policy | Groups | Credits used | Period limit | Issue | Fix |"
    $Result += "`n| --- | --- | --- | --- | --- | --- |"
    foreach ($Item in ($Findings | Sort-Object Policy)) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Policy) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Groups) | $($Item.Used) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Limit) | " +
            "$(ConvertTo-AIGovMarkdownCell -Text $Item.Issue) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Fix) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
