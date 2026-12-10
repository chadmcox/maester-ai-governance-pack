function Test-MPAIGOV1066 {
    <#
    .SYNOPSIS
    Finds Copilot governance settings that don't match your baseline in a Power Platform environment.
    .DESCRIPTION
    Reads the Copilot governance settings of every environment from the Power Platform API (GET
    copilotgovernance/environments/{id}/settings, api-version 2024-10-01) with Maester's Azure sign-in, and
    compares each setting named in AIGOV.CopilotSettingBaseline (entries like CopilotStudio_CUAEnabled=false)
    with its current value. Environments come from the Power Platform inventory in Azure Resource Graph. The
    default baseline turns off computer use in Copilot Studio and data movement across geographies. An empty
    baseline skips the test. A setting that isn't returned for an environment is listed, not failed.
    Environments the API can't read (no access, or 404) are listed; if none can be read, the test skips.
    .PARAMETER Baseline
    Settings that must have a value, as settingName=value.
    .EXAMPLE
    Test-MPAIGOV1066
    .LINK
    https://learn.microsoft.com/rest/api/power-platform/copilotgovernance/copilot-settings/list-copilot-settings
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1066',
        Title        = 'Copilot governance settings should match your baseline in every environment',
        Product      = 'azure',
        Feature      = 'settings',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:CM-6',
        Service      = 'Azure',
        Permission   = ('Graph:Role:AI Reader | Graph:Role:Global Reader', 'PowerPlatform:Delegated:CopilotGovernance.Settings.Read'),
        Tag          = ('AIGOV.Environments', 'AIGOV.Lifecycle'),
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.CopilotSettingBaseline')]
        [string[]]$Baseline = @('CopilotStudio_CUAEnabled=false', '__CrossGeoDataMovement__=false')
    )

    $Expected = @{}
    foreach ($Entry in @($Baseline | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $Name, $Value = $Entry -split '=', 2
        if ($Name.Trim() -and $null -ne $Value) { $Expected[$Name.Trim()] = $Value.Trim() }
    }
    if ($Expected.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Set AIGOV.CopilotSettingBaseline to the settings you require, as settingName=value (for example 'CopilotStudio_CUAEnabled=false')."
        return $null
    }

    try {
        $Inventory = Get-AIGovCopilotStudioAgent
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for the Power Platform inventory." -SkippedError $_
        return $null
    }
    if ($null -eq $Inventory) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (Get-AIGovPowerPlatformSkipMessage)
        return $null
    }

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $Unread = [System.Collections.Generic.List[string]]::new()
    $Missing = [System.Collections.Generic.List[string]]::new()
    $Read = 0
    foreach ($Environment in $Inventory.Environments) {
        $Settings = try { Get-AIGovCopilotSetting -EnvironmentId ([string]$Environment.environmentId) } catch { Write-Verbose "Couldn't read settings of $($Environment.environmentId): $($_.Exception.Message)"; $null }
        if ($null -eq $Settings) { $Unread.Add([string]$Environment.environmentName); continue }
        $Read++
        $ByName = @{}
        foreach ($Setting in $Settings) { $ByName[[string]$Setting.settingName] = $Setting }
        foreach ($Name in $Expected.Keys) {
            if (-not $ByName.ContainsKey($Name)) { $Missing.Add("$Name in $($Environment.environmentName)"); continue }
            $Actual = [string]$ByName[$Name].value
            if ($Actual -ine $Expected[$Name]) {
                $Findings.Add([pscustomobject]@{
                        'Environment' = [string]$Environment.environmentName
                        'Setting'     = [string]$ByName[$Name].displayName
                        'Name'        = $Name
                        'Current'     = $Actual
                        'Required'    = $Expected[$Name]
                    })
            }
        }
    }

    if ($Read -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't read the Copilot governance settings of any environment. The Power Platform API needs a Copilot Governance settings read permission for the Azure identity Maester uses."
        return $null
    }
    $Notes = @(
        if ($Unread.Count -gt 0) { "Couldn't read the settings of $($Unread.Count) environment(s): $($Unread -join ', ')." }
        if ($Missing.Count -gt 0) { "Not returned by the API (check the setting name): $($Missing -join '; ')." }
    )

    if ($Findings.Count -eq 0 -and ($Missing.Count -gt 0 -or $Unread.Count -gt 0)) {
        # Settings the API didn't return, or environments that couldn't be read, weren't compared, so
        # the check can't say every baseline setting matches.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@("Partial check: no setting that could be compared differs from the baseline, but not every baseline setting could be compared.") + $Notes) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result ((@("Well done. All $($Expected.Count) baseline setting(s) match in $Read environment(s).") + $Notes) -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) setting(s) that don't match the baseline across $Read environment(s)."
        $Findings | Sort-Object Environment, Name | ConvertTo-AIGovMarkdownTable -Property 'Environment', 'Setting', 'Name', 'Current', 'Required'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
