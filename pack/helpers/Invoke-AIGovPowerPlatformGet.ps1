function Invoke-AIGovPowerPlatformGet {
    <#
    .SYNOPSIS
    Returns every item of a Power Platform API GET call, following @odata.nextLink.
    .DESCRIPTION
    Calls https://api.powerplatform.com with the Azure sign-in Maester already has (token resource
    https://api.powerplatform.com), the same way Get-AIGovCopilotSetting does. Returns $null for 401 and 403
    (no access) so callers can tell "couldn't look" from "nothing there". Other errors are left to the caller.

    A response with a value property is a page: its items are returned and @odata.nextLink is followed. A
    response that is a bare array is returned as is. A repeated nextLink throws instead of looping.
    .PARAMETER Path
    The path and query after https://api.powerplatform.com/, including api-version, such as
    licensing/billingPolicies?api-version=2024-10-01.
    .EXAMPLE
    Invoke-AIGovPowerPlatformGet -Path 'licensing/allocationsByEnvironment?api-version=2024-10-01'
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $Token = (Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com' -ErrorAction Stop).Token
    if ($Token -is [securestring]) { $Token = $Token | ConvertFrom-SecureString -AsPlainText }
    $Uri = "https://api.powerplatform.com/$($Path.TrimStart('/'))"
    $Seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $Items = [System.Collections.Generic.List[object]]::new()
    while ($Uri) {
        try {
            $Response = Invoke-RestMethod -Method Get -ErrorAction Stop -Headers @{ Authorization = "Bearer $Token" } -Uri $Uri
        } catch {
            if (([string]$_ + ' ' + $_.Exception.Message) -match '\b(401|403)\b') { return $null }
            throw
        }
        $Uri = $null
        if ($null -eq $Response) { break }
        if ($Response -is [array]) {
            foreach ($Item in $Response) { if ($null -ne $Item) { $Items.Add($Item) } }
            break
        }
        if ($Response.PSObject.Properties.Match('value').Count -gt 0) {
            foreach ($Item in @($Response.value)) { if ($null -ne $Item) { $Items.Add($Item) } }
            $Next = [string]$Response.'@odata.nextLink'
            if ($Next) {
                if (-not $Seen.Add($Next)) { throw "Power Platform API returned a repeated nextLink: $Path" }
                $Uri = $Next
            }
        } else {
            $Items.Add($Response)
        }
    }
    , $Items.ToArray()
}
