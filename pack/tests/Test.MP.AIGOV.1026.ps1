function Test-MPAIGOV1026 {
    <#
    .SYNOPSIS
    Finds enabled Copilot spending policies with no working budget alert.
    .DESCRIPTION
    For every enabled spendingPolicy, reads emailThresholdSettings and its recipients (beta Cost
    Management API) and applies the alert rules from chadmcox/Copilot "Billing Health Check":
      - Medium: no email alert (emailThresholdSettings missing or isEnabled false).
      - Medium: the alert is on but its thresholds collection is empty, so it never fires.
      - Medium: an alert recipient is disabled or no longer exists.
      - Low:    the alert has only one recipient.
      - Low:    the thresholds miss a level in AlertPercentages (default 50, 80 and 100 percent of the period
                limit), so people aren't warned in steps before they're blocked. Percentage thresholds are
                compared directly; a threshold in credits is converted with the policy's period limit, and one
                that can't be converted leaves the check partial. An empty list turns this rule off.
    Without a working alert, nobody hears about a policy nearing its limit until users are blocked.

    The rules apply to any policy type. For a policy whose @odata.type the API doesn't document (possibly a
    Copilot Studio resource-based policy), a 404 on emailThresholdSettings isn't read as "no alert": the
    policy is listed as not judged. When such policies are the only enabled ones and nothing is found, the
    check skips as partial.
    .PARAMETER AlertPercentages
    Alert levels, in percent of the policy's period limit, that every enabled alert should include.
    .EXAMPLE
    Test-MPAIGOV1026
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/overview
    .LINK
    https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#add-identity-based-spending-policy
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1026',
        Title        = 'Enabled spending policy should alert at least two active recipients',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Permission   = ('Graph:Scope:CopilotCostManagement-Policy.Read.All', 'Graph:Scope:User.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.SpendingAlertPercentages')]
        [string[]] $AlertPercentages = @('50', '80', '100')
    )

    $Wanted = @(
        foreach ($Level in $AlertPercentages) {
            $Number = 0.0
            if ([double]::TryParse([string]$Level, [System.Globalization.NumberStyles]::Float,
                    [System.Globalization.CultureInfo]::InvariantCulture, [ref]$Number) -and $Number -gt 0) { $Number }
        }
    )

    try {
        Write-Verbose 'Reading enabled Copilot spending policies.'
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status', 'periodLimit')
        ) | Where-Object { [string]$_.status -eq 'enabled' }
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

    $Policies = @($Policies)
    if ($Policies.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No enabled Copilot spending policies were found in the tenant.'
        return $true
    }

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $Unread = [System.Collections.Generic.List[string]]::new()
    $UserCache = @{}
    $UnreadAlertCount = 0
    $NotJudged = [System.Collections.Generic.List[string]]::new()

    foreach ($Policy in $Policies) {
        $Name = [string]$Policy.displayName
        $Base = "copilot/costManagement/spendingPolicies/$($Policy.id)/emailThresholdSettings"
        $Kind = Get-AIGovSpendingPolicyKind -Policy $Policy

        $Alert = $null
        try {
            $Alert = Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri $Base
        } catch {
            if (-not (Test-AIGovNotFoundError -ErrorRecord $_)) {
                Write-Verbose "Couldn't read alert settings for $($Policy.id): $($_.Exception.Message)"
                $Unread.Add($Name)
                $UnreadAlertCount++
                continue
            }
            # The alert endpoint is documented for the identity-based types only.
            if (-not $Kind.Documented) {
                $NotJudged.Add($Kind.Label)
                continue
            }
        }

        if (-not $Alert -or -not [bool]$Alert.isEnabled) {
            $Findings.Add([pscustomobject]@{ Policy = $Name; Severity = 'Medium'; Target = '-'; Check = 'No email alert'; Fix = 'Turn on an alert at 50%, 80% and 100% with two owners as recipients.' })
            continue
        }

        # An explicit empty thresholds array clears every threshold but keeps the alert and its
        # recipients, so the alert never fires. A response without the property is unread.
        $HasThresholdsProperty = if ($Alert -is [System.Collections.IDictionary]) { $Alert.Contains('thresholds') } else { @($Alert.PSObject.Properties.Name) -contains 'thresholds' }
        if (-not $HasThresholdsProperty) { $Unread.Add("$Name (alert thresholds)") }
        if ($HasThresholdsProperty -and @($Alert.thresholds | Where-Object { $null -ne $_ }).Count -eq 0) {
            $Findings.Add([pscustomobject]@{ Policy = $Name; Severity = 'Medium'; Target = '-'; Check = 'Email alert has no thresholds'; Fix = 'Add thresholds at 50%, 80% and 100% of the limit.' })
        }

        # Warn in steps: every wanted level should have a threshold within one percentage point.
        $Thresholds = @($Alert.thresholds | Where-Object { $null -ne $_ })
        if ($HasThresholdsProperty -and $Thresholds.Count -gt 0 -and $Wanted.Count -gt 0) {
            $Period = Get-AIGovSpendingLimit -Limit $Policy.periodLimit
            $Levels = [System.Collections.Generic.List[double]]::new()
            $Unconverted = 0
            foreach ($Threshold in $Thresholds) {
                $Value = 0.0
                if (-not [double]::TryParse([string]$Threshold.value, [System.Globalization.NumberStyles]::Float,
                        [System.Globalization.CultureInfo]::InvariantCulture, [ref]$Value)) { $Unconverted++; continue }
                $Kind = [string]$Threshold.'@odata.type'
                if ($Kind -match '(?i)percentageCostManagementAlertThreshold$') {
                    $Levels.Add($Value)
                } elseif ($Kind -match '(?i)absoluteCostManagementAlertThreshold$' -and $Period.Known -and -not $Period.Unlimited -and $Period.Value -gt 0) {
                    $Levels.Add(100 * $Value / $Period.Value)
                } else {
                    $Unconverted++
                }
            }
            $Missing = @($Wanted | Where-Object { $Want = $_; @($Levels | Where-Object { [math]::Abs($_ - $Want) -le 1 }).Count -eq 0 })
            if ($Missing.Count -gt 0) {
                $MissingText = ($Missing | ForEach-Object { "$_%" }) -join ', '
                if ($Unconverted -gt 0) {
                    $Unread.Add("$Name (alert threshold levels)")
                } else {
                    $Findings.Add([pscustomobject]@{
                        Policy = $Name; Severity = 'Low'; Target = '-'; Check = "Alert thresholds miss $MissingText of the limit"
                        Fix = "Add thresholds at $(($Wanted | ForEach-Object { "$_%" }) -join ', ') so people are warned before they're blocked."
                    })
                }
            }
        }

        try {
            $Recipients = @(Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri "$Base/recipients") |
                Where-Object { $_ -and -not [string]::IsNullOrWhiteSpace([string]$_.id) }
        } catch {
            Write-Verbose "Couldn't read alert recipients for $($Policy.id): $($_.Exception.Message)"
            $Unread.Add("$Name (recipients)")
            continue
        }
        $Recipients = @($Recipients)

        if ($Recipients.Count -lt 2) {
            $Findings.Add([pscustomobject]@{ Policy = $Name; Severity = 'Low'; Target = '-'; Check = "Only $($Recipients.Count) alert recipient(s)"; Fix = 'Add a second recipient.' })
        }

        foreach ($Recipient in $Recipients) {
            $Id = [string]$Recipient.id
            if (-not $UserCache.ContainsKey($Id)) {
                try {
                    $UserCache[$Id] = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "users/$Id" -Select @('id', 'userPrincipalName', 'accountEnabled')
                } catch {
                    if (Test-AIGovNotFoundError -ErrorRecord $_) {
                        $UserCache[$Id] = 'NotFound'
                    } else {
                        Write-Verbose "Couldn't read recipient $Id`: $($_.Exception.Message)"
                        $UserCache[$Id] = 'Unread'
                    }
                }
            }
            $User = $UserCache[$Id]
            if ($User -is [string] -and $User -eq 'Unread') { $Unread.Add("$Name (recipient $Id)"); continue }
            if ($User -is [string] -and $User -eq 'NotFound') {
                $Findings.Add([pscustomobject]@{ Policy = $Name; Severity = 'Medium'; Target = $Id; Check = 'Alert recipient no longer exists'; Fix = 'Replace the recipient.' })
            } elseif (-not [bool]$User.accountEnabled) {
                $Findings.Add([pscustomobject]@{ Policy = $Name; Severity = 'Medium'; Target = [string]$User.userPrincipalName; Check = 'Alert recipient is disabled'; Fix = 'Replace the recipient.' })
            }
        }
    }

    $UnreadText = ''
    if ($Unread.Count -gt 0) {
        $UnreadText = " $($Unread.Count) item(s) couldn't be read and aren't reflected in this result: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', ')."
    }

    if ($NotJudged.Count -gt 0) {
        $UnreadText += " $($NotJudged.Count) enabled policy(ies) returned no alert settings and weren't judged: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }
    $Judged = $Policies.Count - $NotJudged.Count

    if ($UnreadAlertCount -gt 0 -and $UnreadAlertCount -ge $Judged -and $Findings.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Error -Result "Couldn't read alert settings for any enabled spending policy.$UnreadText"
        return $null
    }

    if ($Findings.Count -eq 0 -and ($Unread.Count -gt 0 -or ($NotJudged.Count -gt 0 -and $Judged -eq 0))) {
        # A check never passes on data it couldn't read, or on policies it couldn't judge when that's all there is.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no alerting problem was found in what could be read.$UnreadText"
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $Judged enabled spending policy(ies) alert at least two active recipients.$UnreadText"
        return $true
    }

    $Rank = @{ High = 0; Medium = 1; Low = 2 }
    $Ordered = @($Findings | Sort-Object @{ Expression = { $Rank[$_.Severity] } }, Policy)
    $Result = "Found $($Findings.Count) alerting problem(s) on enabled spending policies.$UnreadText"
    $Result += "`n`n| Policy | Severity | Recipient | Check | Fix |"
    $Result += "`n| --- | --- | --- | --- | --- |"
    foreach ($Item in $Ordered) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Policy) | $($Item.Severity) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Target) | " +
            "$(ConvertTo-AIGovMarkdownCell -Text $Item.Check) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Fix) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity $Ordered[0].Severity
    return $false
}
