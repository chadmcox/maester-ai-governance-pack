function Test-MPAIGOV1091 {
    <#
    .SYNOPSIS
    Checks that Copilot retention doesn't depend on a legacy 'Teams chats and Copilot interactions' policy.
    .DESCRIPTION
    Beginning Jan 15, 2027, Microsoft Purview treats retention policies for the legacy location
    'Teams chats and Copilot interactions' as Teams-only. Microsoft 365 Copilot interactions, including
    ones already retained, are no longer retained or deleted by them. Get-RetentionCompliancePolicy
    still shows these policies as covering Teams and Copilot, so a tenant that relies on one loses
    Copilot retention without any change in what the cmdlet returns.

    Reads app retention policies from Security & Compliance PowerShell (Get-MtExo -Request
    AppRetentionCompliancePolicy). The test passes when an enabled policy's Applications include
    M365Copilot (the 'Microsoft Copilot experiences' location, for example User:M365Copilot).

    Otherwise it reads the legacy retention policies (Get-MtExo -Request RetentionCompliancePolicy).
    A legacy policy covers Copilot when it's enabled, has a Teams chats location (TeamsChatLocation),
    a MicrosoftCopilotLocation or a Copilot workload, and hasn't been made Teams-only (its
    Applications don't include TeamsChatUserInteractions). If one does, the test fails (Medium).

    The test never passes on the legacy result. It skips when Security & Compliance isn't connected, the
    read is denied, Get-AppRetentionCompliancePolicy isn't available, or either read fails. When neither
    surface has a Copilot policy, it skips and leaves that finding to MT.1176.
    .EXAMPLE
    Test-MPAIGOV1091
    .LINK
    https://learn.microsoft.com/purview/create-retention-policies
    .LINK
    https://learn.microsoft.com/purview/retention-cmdlets
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1091',
        Title        = 'Copilot retention should not depend on a legacy ''Teams chats and Copilot interactions'' policy',
        Product      = 'purview',
        Feature      = 'data-lifecycle-management',
        Area         = 'data-protection',
        ResourceType = 'Policy',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:SI-12',
        Permission   = 'SecurityCompliance:Role:View-Only Retention Management',
        Service      = 'SecurityCompliance',
        Tag          = 'AIGOV.ComplianceAudit',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $NotFound = { param($Record) $Record.Exception -is [System.Management.Automation.CommandNotFoundException] -or [string]$Record.Exception.Message -match '(?i)is not recognized' }
    $Denied = { param($Record) [string]$Record.Exception.Message -match '(?i)403|forbidden|access denied|not authorized' }
    $ListText = { param($Value) (@($Value | Where-Object { $_ } | ForEach-Object { [string]$_ }) -join ', ') }

    $AppPolicies = @()
    $AppError = $null
    try {
        Write-Verbose 'Reading app retention policies.'
        $AppPolicies = @(Get-MtExo -Request AppRetentionCompliancePolicy | Where-Object { $null -ne $_ })
        # Get-MtExo returns a string, not policies, when it doesn't know the request.
        if (@($AppPolicies | Where-Object { $_ -is [string] }).Count -gt 0) { throw "Get-MtExo couldn't read app retention policies: $($AppPolicies -join ' ')" }
    } catch {
        $AppError = $_
    }

    # 'Microsoft Copilot experiences' must be set with all its values, M365Copilot among them.
    $CopilotApp = @(
        $AppPolicies | Where-Object { (& $ListText $_.Applications) -match '(?i)(^|[:,\s])M365Copilot(?=$|[,\s])' } |
            Select-Object @{ n = 'Policy'; e = { [string]$_.Name } }, @{ n = 'Enabled'; e = { $_.Enabled -eq $true } },
                @{ n = 'Applications'; e = { & $ListText $_.Applications } }
    )
    $EnabledApp = @($CopilotApp | Where-Object Enabled)

    if (-not $AppError -and $EnabledApp.Count -gt 0) {
        $Table = $EnabledApp | Sort-Object Policy | ConvertTo-AIGovMarkdownTable -Property 'Policy', 'Applications'
        Add-MtTestResultDetail -Result (
            "Well done. $($EnabledApp.Count) enabled app retention polic(ies) include Microsoft 365 Copilot, so Copilot retention doesn't depend on a legacy 'Teams chats and Copilot interactions' policy.`n`n$Table"
        )
        return $true
    }

    try {
        Write-Verbose 'Reading legacy retention policies.'
        $LegacyPolicies = @(Get-MtExo -Request RetentionCompliancePolicy | Where-Object { $null -ne $_ })
        if (@($LegacyPolicies | Where-Object { $_ -is [string] }).Count -gt 0) { throw "Get-MtExo couldn't read retention policies: $($LegacyPolicies -join ' ')" }
    } catch {
        if (& $NotFound $_) {
            Add-MtTestResultDetail -SkippedBecause NotConnectedSecurityCompliance
        } elseif (& $Denied $_) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    # The legacy read worked, so the session is connected; an app read failure is about that cmdlet.
    if ($AppError) {
        if (& $NotFound $AppError) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "Get-AppRetentionCompliancePolicy isn't available in this Security & Compliance session, so retention policies for the 'Microsoft Copilot experiences' location can't be read. Update the ExchangeOnlineManagement module, reconnect, then re-run this check."
            )
        } elseif (& $Denied $AppError) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $AppError
        }
        return $null
    }

    # Get still shows a legacy policy as Teams + Copilot after Jan 15, 2027. A policy split off with
    # -Applications User:TeamsChatUserInteractions is Teams-only and doesn't count.
    $Legacy = @(
        $LegacyPolicies | Where-Object {
            $Copilot = @($_.TeamsChatLocation | Where-Object { $_ }).Count -gt 0 -or
                @($_.MicrosoftCopilotLocation | Where-Object { $_ }).Count -gt 0 -or
                (& $ListText $_.Workload) -match '(?i)Copilot'
            $Copilot -and $_.Enabled -eq $true -and (& $ListText $_.Applications) -notmatch '(?i)TeamsChatUserInteractions'
        } | Select-Object @{ n = 'Policy'; e = { [string]$_.Name } },
            @{ n = 'Teams chats'; e = { $Chats = & $ListText $_.TeamsChatLocation; if ($Chats) { $Chats } else { 'Not listed' } } }
    )

    if ($Legacy.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "No enabled retention policy covers Microsoft 365 Copilot, either as an app retention policy for 'Microsoft Copilot experiences' or as a legacy 'Teams chats and Copilot interactions' policy. MT.1176 reports that finding; create a policy for 'Microsoft Copilot experiences', then re-run this check."
        )
        return $null
    }

    $When = if ([datetime]::UtcNow -lt [datetime]::new(2027, 1, 15, 0, 0, 0, [System.DateTimeKind]::Utc)) {
        'Beginning Jan 15, 2027, Microsoft Purview treats these policies as Teams-only'
    } else {
        'Since Jan 15, 2027, Microsoft Purview treats these policies as Teams-only'
    }
    $Disabled = @($CopilotApp | Where-Object { -not $_.Enabled })
    $DisabledNote = if ($Disabled.Count -gt 0) {
        "`n`n$($Disabled.Count) app retention polic(ies) for Microsoft 365 Copilot are turned off: $(@($Disabled | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.Policy }) -join ', ')."
    }
    $Table = $Legacy | Sort-Object Policy | ConvertTo-AIGovMarkdownTable -Property 'Policy', 'Teams chats'
    Add-MtTestResultDetail -Severity 'Medium' -Result (
        "$($Legacy.Count) legacy 'Teams chats and Copilot interactions' retention polic(ies) cover Microsoft 365 Copilot, and no enabled app retention policy does. " +
        "$($When): Copilot interactions, including ones already retained, are no longer retained or deleted by them. Get-RetentionCompliancePolicy still shows them as covering Copilot." +
        "`n`n$Table$DisabledNote`n`nCreate a retention policy for the 'Microsoft Copilot experiences' location."
    )
    return $false
}
