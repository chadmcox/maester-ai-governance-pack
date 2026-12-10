<#
.SYNOPSIS
Dumps the Copilot governance settings the Power Platform API returns, so tests can be written against real setting names.
.DESCRIPTION
Dev tool, not part of the installable pack. Calls the Copilot Settings operations of the Power Platform API
(version 2024-10-01):

- POST https://api.powerplatform.com/copilotgovernance/settings/fetchSummary  (tenant summary)
- GET  https://api.powerplatform.com/copilotgovernance/environments/{environmentId}/settings  (one environment)

Environment IDs come from the PowerPlatformResources table in Azure Resource Graph, because the Power
Platform inventory API refuses service principals. Settings are written to a CSV and a JSON file so the
setting names, valueType, enabledStatus and platformProduct can be reviewed.

Delegated permission: CopilotGovernance.Settings.Read. Service principals need a Power Platform RBAC role;
that access path hasn't been validated here. A 403 alone doesn't identify the missing permission or role.

Needs: Az.Accounts, a signed-in Az context (Connect-AzAccount). Read-only. Follows all Resource Graph pages;
an incomplete inventory stops the export instead of silently omitting environments.
.PARAMETER OutputPath
Folder for the CSV and JSON files. Default: the current folder.
.PARAMETER PlatformProduct
Keep only settings for this product (for example CopilotStudio). Default: keep all.
.EXAMPLE
./Get-CopilotGovernanceSetting.ps1 -PlatformProduct CopilotStudio
.LINK
https://learn.microsoft.com/power-platform/admin/programmability-permission-reference
.LINK
https://learn.microsoft.com/azure/governance/resource-graph/concepts/work-with-data#paging-results
#>
[CmdletBinding()]
param(
    [string]$OutputPath = (Get-Location).Path,
    [string]$PlatformProduct
)

$ApiVersion = '2024-10-01'
$Token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com' -ErrorAction Stop).Token
if ($Token -is [securestring]) { $Token = $Token | ConvertFrom-SecureString -AsPlainText }
$Headers = @{ Authorization = "Bearer $Token" }

# Tenant summary
$Summary = try {
    (Invoke-RestMethod -Method Post -Uri "https://api.powerplatform.com/copilotgovernance/settings/fetchSummary?api-version=$ApiVersion" -Headers $Headers).results
} catch { Write-Warning "fetchSummary failed: $($_.Exception.Message)"; @() }

# Environments from Azure Resource Graph (tenant scope)
$Tenant = (Get-AzContext).Tenant.Id
$Payload = @{
    query = "PowerPlatformResources | where type =~ 'microsoft.powerplatform/environments' | project id, environmentId = name | order by id asc"
    options = @{ '$top' = 1000 }
}
$SeenTokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$EnvironmentIds = @(
    do {
        $Response = Invoke-AzRestMethod -Method POST -Path '/providers/Microsoft.ResourceGraph/resources?api-version=2022-10-01' `
            -Payload ($Payload | ConvertTo-Json) -ErrorAction Stop
        if ($Response.StatusCode -lt 200 -or $Response.StatusCode -ge 300) {
            throw "Resource Graph inventory request failed with HTTP $($Response.StatusCode)."
        }
        $Page = $Response.Content | ConvertFrom-Json -ErrorAction Stop
        $Page.data | ForEach-Object environmentId
        $Next = [string]$Page.'$skipToken'
        if ($Next) {
            if (-not $SeenTokens.Add($Next)) { throw 'Resource Graph returned a repeated continuation token.' }
            $Payload.options['$skipToken'] = $Next
        } elseif ([string]$Page.resultTruncated -eq 'true') {
            throw 'Resource Graph returned a truncated inventory without a continuation token.'
        }
    } while ($Next)
)
Write-Verbose "Environments found: $($EnvironmentIds.Count) (tenant $Tenant)"

$Settings = foreach ($EnvironmentId in $EnvironmentIds) {
    try {
        (Invoke-RestMethod -Method Get -Uri "https://api.powerplatform.com/copilotgovernance/environments/$EnvironmentId/settings?api-version=$ApiVersion" -Headers $Headers).results
    } catch { Write-Warning "settings for $EnvironmentId failed: $($_.Exception.Message)" }
}

if ($PlatformProduct) {
    $Summary = @($Summary | Where-Object platformProduct -EQ $PlatformProduct)
    $Settings = @($Settings | Where-Object platformProduct -EQ $PlatformProduct)
}

$Stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$Summary | Select-Object settingName, displayName, platformProduct, category, settingState, valueType, enabledStatus, enabledPercentage |
    Export-Csv -NoTypeInformation -Path (Join-Path $OutputPath "copilot-settings-summary-$Stamp.csv")
$Settings | Select-Object environmentId, settingName, displayName, platformProduct, category, settingState, valueType, enabledStatus, value, defaultValue |
    Export-Csv -NoTypeInformation -Path (Join-Path $OutputPath "copilot-settings-environments-$Stamp.csv")
@{ summary = $Summary; environments = $Settings } | ConvertTo-Json -Depth 10 | Set-Content -Path (Join-Path $OutputPath "copilot-settings-$Stamp.json")
"Summary settings: $(@($Summary).Count). Environment settings: $(@($Settings).Count). Files in $OutputPath"
