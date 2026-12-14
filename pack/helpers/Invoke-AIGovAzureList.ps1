function Invoke-AIGovAzureList {
    <#
    .SYNOPSIS
    Returns every item of an Azure Resource Manager list call, following nextLink.
    .DESCRIPTION
    Calls Invoke-MtAzureRequest and follows nextLink until the last page. Returns $null when Azure
    Resource Manager answers 401 or 403 on any page (Invoke-MtAzureRequest returns $null for those),
    and an empty array when the list is empty, so callers can tell "no items" apart from "couldn't look".
    A repeated nextLink throws instead of looping or returning partial data. Invoke-MtAzureRequest
    returns the parsed error body for other errors (400, 404, 429, 5xx), so a response without a
    'value' property throws too.

    Invoke-MtAzureRequest always adds ?api-version=, so the rest of the nextLink query (the skip token)
    rides along in -ApiVersion.
    .PARAMETER RelativeUri
    The resource path, such as /subscriptions/{id}/.../accounts/{name}/deployments.
    .PARAMETER ApiVersion
    The ARM api-version for the call.
    .EXAMPLE
    Invoke-AIGovAzureList -RelativeUri "$AccountId/deployments" -ApiVersion '2024-10-01'
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RelativeUri,

        [Parameter(Mandatory = $true)]
        [string]$ApiVersion
    )

    $Path = $RelativeUri
    $Version = $ApiVersion
    $Denied = $false
    $SeenLinks = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $Items = @(
        do {
            $Next = $null
            $Response = Invoke-MtAzureRequest -RelativeUri $Path -ApiVersion $Version
            if ($null -eq $Response) { $Denied = $true; break }
            if ($null -eq $Response.value) {
                throw "Azure list request failed: $Path $($Response.error.code) $($Response.error.message)"
            }
            $Response.value | Where-Object { $null -ne $_ }
            $Next = [string]$Response.nextLink
            if ($Next) {
                if (-not $SeenLinks.Add($Next)) { throw "Azure list returned a repeated nextLink: $Path" }
                $Uri = [uri]$Next
                $Path = $Uri.AbsolutePath
                $Rest = @($Uri.Query.TrimStart('?') -split '&' | Where-Object { $_ -and $_ -notmatch '^api-version=' })
                $Version = (@($ApiVersion) + $Rest) -join '&'
            }
        } while ($Next)
    )
    if ($Denied) { return $null }
    , $Items
}
