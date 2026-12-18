function Test-MPAIGOV1044 {
    <#
    .SYNOPSIS
    Checks that Copilot and AI interaction audit records are kept at least as long as you require.
    .DESCRIPTION
    Reads audit log retention policies with Get-UnifiedAuditLogRetentionPolicy (Security & Compliance
    PowerShell). With MinimumRetention SixMonths and no covering policy, the 180-day default passes. A policy covers Copilot interactions when its RecordTypes include CopilotInteraction
    (Microsoft 365 Copilot, Copilot Chat, Cowork, Security Copilot and Copilot Studio agents), or are
    empty (all record types), and it isn't narrowed by Operations or UserIds. When several apply, the one
    with the highest priority (lowest Priority number) wins. The test fails when no such policy exists, or
    the winning one keeps records for less than MinimumRetention (default TwelveMonths). It skips when the
    winner can't be told or its duration isn't recognized.

    Without a policy, CopilotInteraction records follow the Audit (Standard) default of 180 days.
    Audit retention policies need Microsoft Purview Audit (Premium); ten-year retention also needs
    the add-on license.

    Coverage of ConnectedAIAppInteraction (custom and third-party AI apps registered in your tenant)
    is reported for information.

    CISA's draft SCuBA agent baseline says agent conversations and actions SHALL be logged and
    retained (MS.SI.5.1) and audit retention for AI interactions SHALL meet records requirements
    (MS.SI.11.4). MT.1172 checks that the unified audit log is on.
    .EXAMPLE
    Test-MPAIGOV1044
    .EXAMPLE
    Test-MPAIGOV1044 -MinimumRetention TenYears
    .LINK
    https://learn.microsoft.com/purview/audit-copilot
    .LINK
    https://learn.microsoft.com/purview/audit-log-retention-policies
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1044',
        Title        = 'Copilot interaction audit records should be retained for at least your required period',
        Product      = 'purview',
        Feature      = 'audit',
        Area         = 'logging-and-detection',
        ResourceType = 'Policy',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AU-11',
        Permission   = 'SecurityCompliance:Role:Organization Configuration',
        Service      = 'SecurityCompliance',
        Tag          = 'AIGOV.ComplianceAudit',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The shortest acceptable retention for CopilotInteraction audit records.
        [MaesterParameter(Setting = 'AIGOV.MinimumAiAuditRetention')]
        [ValidateSet('SixMonths', 'NineMonths', 'TwelveMonths', 'TenYears')]
        [string]$MinimumRetention = 'TwelveMonths'
    )

    # Retention in months. The 7 day and 30 day options are shorter than any minimum.
    $Months = @{
        SevenDays = 0; ThirtyDays = 1; OneMonth = 1; ThreeMonths = 3; SixMonths = 6; NineMonths = 9; TwelveMonths = 12
        OneYear = 12; ThreeYears = 36; FiveYears = 60; SevenYears = 84; TenYears = 120
    }

    try {
        Write-Verbose 'Reading audit log retention policies.'
        $Policies = @(Get-UnifiedAuditLogRetentionPolicy -ErrorAction Stop)
    } catch {
        $Message = [string]$_.Exception.Message
        if ($_.Exception -is [System.Management.Automation.CommandNotFoundException] -or $Message -match 'is not recognized') {
            Add-MtTestResultDetail -SkippedBecause NotConnectedSecurityCompliance
        } elseif ($Message -match '(?i)403|forbidden|access denied|not authorized|license') {
            Add-MtTestResultDetail -SkippedBecause NotLicensedAdvAudit
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Rows = @(
        $Policies | Where-Object { $null -ne $_ -and $_.Enabled -ne $false -and @($_.Operations | Where-Object { $_ }).Count -eq 0 -and @($_.UserIds | Where-Object { $_ }).Count -eq 0 } |
            Select-Object @{ n = 'Policy'; e = { [string]$_.Name } },
                @{ n = 'RecordTypes'; e = { @($_.RecordTypes | Where-Object { $_ } | ForEach-Object { [string]$_ }) } },
                @{ n = 'Duration'; e = { [string]$_.RetentionDuration } },
                @{ n = 'Priority'; e = { if ($null -ne $_.Priority) { [int]$_.Priority } } }
    )

    # A policy with no record types applies to all of them. A lower Priority number wins.
    $Copilot = @($Rows | Where-Object { $_.RecordTypes.Count -eq 0 -or $_.RecordTypes -contains 'CopilotInteraction' } | Sort-Object Priority)
    $Connected = @($Rows | Where-Object { $_.RecordTypes.Count -eq 0 -or $_.RecordTypes -contains 'ConnectedAIAppInteraction' } | Sort-Object Priority)
    $ConnectedNote = if ($Connected.Count -gt 0) {
        "`n`nFor information: ConnectedAIAppInteraction records are kept for $($Connected[0].Duration) by '$($Connected[0].Policy)'."
    } else {
        "`n`nFor information: no audit retention policy covers ConnectedAIAppInteraction (custom and third-party AI apps registered in your tenant)."
    }

    if ($Copilot.Count -gt 1 -and @($Copilot | Where-Object { $null -eq $_.Priority }).Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "$($Copilot.Count) audit retention policies cover CopilotInteraction and their priority couldn't be read, so the one that applies can't be told."
        return $null
    }
    if ($Copilot.Count -gt 0 -and -not $Months.ContainsKey($Copilot[0].Duration)) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The audit retention policy that applies to CopilotInteraction, '$($Copilot[0].Policy)', has a duration this test doesn't recognize: '$($Copilot[0].Duration)'."
        return $null
    }

    if ($Copilot.Count -gt 0 -and $Months[$Copilot[0].Duration] -ge $Months[$MinimumRetention]) {
        Add-MtTestResultDetail -Result (
            "Well done. '$($Copilot[0].Policy)' keeps CopilotInteraction audit records for $($Copilot[0].Duration) (minimum $MinimumRetention).$ConnectedNote"
        )
        return $true
    }

    # With no policy at all, records follow the 180-day default, which meets a six-month minimum. A policy
    # narrowed to some users or operations could keep their records for less, so that isn't a pass.
    if ($Copilot.Count -eq 0 -and $Months[$MinimumRetention] -le 6) {
        $Shorter = @($Policies | Where-Object {
                $null -ne $_ -and $_.Enabled -ne $false -and
                @($_.RecordTypes | Where-Object { $_ } | ForEach-Object { [string]$_ }) -contains 'CopilotInteraction' -and
                (-not $Months.ContainsKey([string]$_.RetentionDuration) -or $Months[[string]$_.RetentionDuration] -lt $Months[$MinimumRetention])
            })
        if ($Shorter.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: the 180-day default meets $MinimumRetention, but $($Shorter.Count) policy(ies) limited to some users or operations may keep CopilotInteraction records for less."
            return $null
        }
        Add-MtTestResultDetail -Result "Well done. No audit retention policy covers CopilotInteraction, so records follow the 180-day default, which meets $MinimumRetention.$ConnectedNote"
        return $true
    }

    $Detail = if ($Copilot.Count -eq 0) {
        'No audit retention policy covers the CopilotInteraction record type, so Copilot and agent interaction records follow the Audit (Standard) default of 180 days.'
    } else {
        "The highest-priority policy covering CopilotInteraction, '$($Copilot[0].Policy)', keeps records for $($Copilot[0].Duration), less than the required $MinimumRetention."
    }
    Add-MtTestResultDetail -Result (
        "$Detail Create an audit retention policy for CopilotInteraction with a duration of at least $MinimumRetention.$ConnectedNote"
    ) -Severity 'Medium'
    return $false
}
