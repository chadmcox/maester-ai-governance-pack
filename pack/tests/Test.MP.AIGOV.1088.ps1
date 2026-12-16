function Test-MPAIGOV1088 {
    <#
    .SYNOPSIS
    Finds Microsoft 365 Copilot licenses that nobody has used for a while.
    .DESCRIPTION
    Reads the tenant's Copilot SKUs (subscribedSkus), the Microsoft 365 Copilot usage report (beta
    copilot/reports/getMicrosoft365CopilotUsageUserDetail(period='D90'), JSON) and the users who hold a
    Copilot license. A seat is unused when the user's Last Activity Date is empty or older than UnusedDays
    before the report refresh date. Licenses assigned less than UnusedDays ago are left out as too new to judge.
    A seat whose Copilot plan is turned off, or whose assignment is in an error state, still consumes a license
    and is reported too.

    When the usage report hides user names (the admin center setting that conceals names in reports), the
    report can't be matched to users. The check then counts unused rows from the report alone, can't leave out
    new licenses, and says so. When the licensed users can't be listed, it does the same.

    Skips when the report is empty while Copilot licenses are assigned, or when it hasn't refreshed for 14
    days. Never passes on data it couldn't read.
    .PARAMETER UnusedDays
    Days without Copilot activity before a licensed seat is reported. Also how long a new license is given.
    .PARAMETER CopilotServicePlanIds
    Service plan IDs that make a SKU a Copilot license.
    .EXAMPLE
    Test-MPAIGOV1088
    .EXAMPLE
    Test-MPAIGOV1088 -UnusedDays 60
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetail
    .LINK
    https://learn.microsoft.com/microsoft-365/admin/activity-reports/microsoft-365-copilot-usage
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1088',
        Title        = 'Microsoft 365 Copilot licenses should be in use',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'User',
        Severity     = 'Medium',
        Permission   = ('Graph:Scope:Reports.Read.All', 'Graph:Scope:User.Read.All', 'Graph:Scope:Organization.Read.All', 'Graph:Role:Reports Reader | Graph:Role:AI Administrator'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.UnusedCopilotLicenseDays')]
        [ValidateRange(7, 180)]
        [int] $UnusedDays = 30,

        [MaesterParameter(Setting = 'AIGOV.CopilotServicePlanIds')]
        [string[]] $CopilotServicePlanIds = @('3f30311c-6b1e-48a4-ab79-725b469da960')
    )

    # 1. Copilot SKUs and how many seats are assigned.
    try {
        $Skus = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'subscribedSkus' -Select @('skuId', 'skuPartNumber', 'consumedUnits', 'servicePlans'))
    } catch {
        Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        return $null
    }
    $SkuPlanIds = @{}
    $Assigned = 0
    foreach ($Sku in $Skus) {
        $Plans = @($Sku.servicePlans | ForEach-Object { [string]$_.servicePlanId } | Where-Object { $_ -in $CopilotServicePlanIds })
        if ($Plans.Count -gt 0) {
            $SkuPlanIds[[string]$Sku.skuId] = $Plans
            $Assigned += [int]$Sku.consumedUnits
        }
    }
    if ($SkuPlanIds.Count -eq 0 -or $Assigned -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No Microsoft 365 Copilot licenses are assigned in this tenant, so none are unused.'
        return $true
    }
    $CopilotSkuIds = @($SkuPlanIds.Keys)

    # 2. The Copilot usage report. Beta returns JSON; v1.0 returns CSV.
    try {
        $Rows = @(Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri "copilot/reports/getMicrosoft365CopilotUsageUserDetail(period='D90')")
    } catch {
        $ReportError = $_
    }
    if ($ReportError) {
        if ($ReportError.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read the Microsoft 365 Copilot usage report (403). It needs Reports.Read.All and, for a signed-in user, " +
                'a role such as Reports Reader or AI Administrator.'
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ReportError
        }
        return $null
    }
    $Rows = @($Rows | Where-Object { $null -ne $_ -and $_.PSObject.Properties.Match('userPrincipalName').Count -gt 0 })
    if ($Rows.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "$Assigned Copilot license(s) are assigned, but the Copilot usage report returned no users. The report can take a few days to fill after licenses are first assigned. Run the check again later."
        )
        return $null
    }
    $RefreshDate = $Rows | ForEach-Object { ConvertTo-AIGovUtcDate -Value $_.reportRefreshDate } | Where-Object { $null -ne $_ } |
        Sort-Object -Descending | Select-Object -First 1
    if ($null -eq $RefreshDate -or $RefreshDate -lt [datetime]::UtcNow.AddDays(-14)) {
        $When = if ($RefreshDate) { $RefreshDate.ToString('yyyy-MM-dd') } else { 'unknown' }
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The Copilot usage report hasn't refreshed in the last 14 days (refresh date: $When), so activity can't be judged."
        return $null
    }
    $Cutoff = $RefreshDate.Date.AddDays(-$UnusedDays)

    $Activity = @{}
    foreach ($Row in $Rows) {
        $Activity[([string]$Row.userPrincipalName).ToLowerInvariant()] = ConvertTo-AIGovUtcDate -Value $Row.lastActivityDate
    }
    $Concealed = @($Rows | Where-Object { [string]$_.userPrincipalName -notmatch '@' }).Count -gt 0

    # 3. The users who hold a Copilot license. Skipped when names are concealed: they can't be matched.
    $Notes = [System.Collections.Generic.List[string]]::new()
    $Users = $null
    if ($Concealed) {
        $Notes.Add('The usage report hides user names, so seats are counted from the report alone and new licenses can''t be left out. To list users, turn off **Display concealed user, group, and site names in all reports** in the Microsoft 365 admin center (Settings, Org settings, Reports).')
    } else {
        try {
            $ById = @{}
            foreach ($SkuId in $CopilotSkuIds) {
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users' -Filter "assignedLicenses/any(x:x/skuId eq $SkuId)" `
                    -Select @('id', 'userPrincipalName', 'accountEnabled', 'assignedLicenses', 'licenseAssignmentStates', 'assignedPlans') |
                    ForEach-Object { if ($_.id) { $ById[[string]$_.id] = $_ } }
            }
            $Users = @($ById.Values)
        } catch {
            Write-Verbose "Couldn't list licensed users: $($_.Exception.Message)"
            $Notes.Add("The licensed users couldn't be listed, so seats are counted from the report alone and new licenses can't be left out.")
        }
    }

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $New = 0
    $Checked = 0
    if ($null -ne $Users) {
        foreach ($User in $Users) {
            $State = Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds $CopilotSkuIds -CopilotServicePlanIds $CopilotServicePlanIds -SkuPlanIds $SkuPlanIds
            if ($State -eq 'None') { continue }
            $Checked++
            $Since = @($User.assignedPlans | Where-Object { [string]$_.servicePlanId -in $CopilotServicePlanIds } |
                    ForEach-Object { ConvertTo-AIGovUtcDate -Value $_.assignedDateTime } | Where-Object { $null -ne $_ } | Sort-Object) | Select-Object -First 1
            $Upn = [string]$User.userPrincipalName
            $Last = if ($Upn -and $Activity.ContainsKey($Upn.ToLowerInvariant())) { $Activity[$Upn.ToLowerInvariant()] } else { $null }
            $Issue = switch ($State) {
                'Turned off' { 'Copilot is turned off in the license, but the seat is still assigned' }
                'Error' { 'The Copilot license assignment has an error, but the seat is still assigned' }
                default {
                    if ($null -ne $Last -and $Last -ge $Cutoff) { $null }
                    elseif ($null -ne $Since -and $Since -gt $Cutoff) { $New++; $null }
                    elseif ($null -eq $Last) { 'No Copilot activity recorded' }
                    else { "No Copilot activity for $UnusedDays days" }
                }
            }
            if ($Issue) {
                $Findings.Add([pscustomobject]@{
                        User     = if ($Upn) { $Upn } else { [string]$User.id }
                        Account  = if ($User.accountEnabled -eq $false) { 'Disabled' } else { 'Enabled' }
                        Last     = if ($Last) { $Last.ToString('yyyy-MM-dd') } else { 'Never' }
                        Assigned = if ($Since) { $Since.ToString('yyyy-MM-dd') } else { 'Unknown' }
                        Issue    = $Issue
                    })
            }
        }
    } else {
        foreach ($Row in $Rows) {
            $Checked++
            $Last = ConvertTo-AIGovUtcDate -Value $Row.lastActivityDate
            if ($null -eq $Last -or $Last -lt $Cutoff) {
                $Findings.Add([pscustomobject]@{ User = [string]$Row.userPrincipalName; Last = if ($Last) { $Last.ToString('yyyy-MM-dd') } else { 'Never' } })
            }
        }
    }

    $Summary = "Report refreshed $($RefreshDate.ToString('yyyy-MM-dd')); $Assigned Copilot license(s) assigned; $Checked seat(s) checked"
    if ($null -ne $Users) { $Summary += "; $New assigned less than $UnusedDays days ago and not judged yet" }
    $Summary += '.'
    $NoteText = if ($Notes.Count -gt 0) { "`n`n" + (($Notes | ForEach-Object { "- $_" }) -join "`n") } else { '' }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. Every checked Copilot license was used in the last $UnusedDays days. $Summary$NoteText"
        return $true
    }

    $Percent = if ($Checked -gt 0) { [math]::Round(100 * $Findings.Count / $Checked) } else { 0 }
    $Result = "Found $($Findings.Count) of $Checked Copilot seat(s) ($Percent%) with no use in the last $UnusedDays days. Reassign or remove them. $Summary$NoteText"
    $MaxRows = 100
    if ($null -ne $Users) {
        $Ordered = @($Findings | Sort-Object Last, User)
        $Result += "`n`n| User | Account | Last Copilot activity | Copilot assigned | Issue |`n| --- | --- | --- | --- | --- |"
        foreach ($Item in ($Ordered | Select-Object -First $MaxRows)) {
            $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.User) | $($Item.Account) | $($Item.Last) | $($Item.Assigned) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Issue) |"
        }
        if ($Ordered.Count -gt $MaxRows) { $Result += "`n`n...and $($Ordered.Count - $MaxRows) more." }
    } else {
        $Never = @($Findings | Where-Object { $_.Last -eq 'Never' }).Count
        $Result += "`n`n$Never of them show no Copilot activity at all. User names are hidden, so they aren't listed."
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
