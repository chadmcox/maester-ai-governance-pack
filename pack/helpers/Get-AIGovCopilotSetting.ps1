function Get-AIGovCopilotSetting {
    <#
    .SYNOPSIS
    Returns the Copilot governance settings of one Power Platform environment from the Power Platform API.
    .DESCRIPTION
    GET https://api.powerplatform.com/copilotgovernance/environments/{environmentId}/settings (api-version
    2024-10-01), called with the Azure sign-in Maester already has (token resource https://api.powerplatform.com).
    The delegated permission is CopilotGovernance.Settings.Read (Power Platform API permission reference);
    service principals are given a Power Platform RBAC role instead, which hasn't been tested here. Returns
    $null for 401, 403 and 404 (no access, or an environment the API doesn't cover) so callers can tell "couldn't
    look" from "no settings"; other errors are left to the caller.
    .PARAMETER EnvironmentId
    The Power Platform environment ID.
    .EXAMPLE
    Get-AIGovCopilotSetting -EnvironmentId $Environment.environmentId
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$EnvironmentId
    )

    $Token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com' -ErrorAction Stop).Token
    if ($Token -is [securestring]) { $Token = $Token | ConvertFrom-SecureString -AsPlainText }
    try {
        $Response = Invoke-RestMethod -Method Get -ErrorAction Stop -Headers @{ Authorization = "Bearer $Token" } `
            -Uri "https://api.powerplatform.com/copilotgovernance/environments/$EnvironmentId/settings?api-version=2024-10-01"
    } catch {
        if (([string]$_ + ' ' + $_.Exception.Message) -match '\b(401|403|404)\b') { return $null }
        throw
    }
    , @($Response.results | Where-Object { $null -ne $_ })
}
