function Test-AIGovCustomPackage {
    <#
    .SYNOPSIS
    Returns $true when a Copilot catalog package is custom or external (not Microsoft-published).
    .DESCRIPTION
    A package is Microsoft-published when its type is 'microsoft' (Learn's packageType enum) or
    'firstParty' (the value observed live). When type is missing, falls back to a short list of Microsoft
    publisher names.
    .EXAMPLE
    Test-AIGovCustomPackage -Package $Package
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $Package
    )

    $Type = [string]$Package.type
    if ([string]::IsNullOrWhiteSpace($Type)) {
        return ([string]$Package.publisher -notin @('Microsoft Corporation', 'Microsoft', 'Microsoft 365', 'Microsoft Copilot Studio'))
    }
    return ($Type -notin @('firstParty', 'microsoft'))
}
