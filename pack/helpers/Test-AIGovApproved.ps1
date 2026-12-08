function Test-AIGovApproved {
    <#
    .SYNOPSIS
    Returns $true when a value matches one of the entries in an approval list setting.
    .DESCRIPTION
    Entries are compared with -like, so they can be exact values or use wildcards. Blank entries never match.
    .EXAMPLE
    Test-AIGovApproved -Value 'User.Read' -Approved $ApprovedScopes
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Approved
    )

    return @($Approved | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $Value -like $_ }).Count -gt 0
}
