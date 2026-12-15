function ConvertTo-AIGovUtcDate {
    <#
    .SYNOPSIS
    Converts a Graph date value to a UTC [datetime], or returns $null when it's empty or unreadable.
    .DESCRIPTION
    ConvertFrom-Json in PowerShell 7 may already have turned an ISO 8601 string into a [datetime]; older
    paths leave it as a string. Both are handled. A value with no time zone is read as UTC. The .NET minimum
    date (year 1), which APIs send for "never", returns $null.
    .EXAMPLE
    ConvertTo-AIGovUtcDate -Value $Package.lastUsedDateTime
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime]) {
        if ($Value.Year -le 1) { return $null }
        if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) { return [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc) }
        return $Value.ToUniversalTime()
    }
    if ($Value -is [datetimeoffset]) { if ($Value.Year -le 1) { return $null }; return $Value.UtcDateTime }
    $Text = [string]$Value
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $Parsed = [datetime]::MinValue
    $Styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    if ([datetime]::TryParse($Text, [System.Globalization.CultureInfo]::InvariantCulture, $Styles, [ref]$Parsed) -and $Parsed.Year -gt 1) { return $Parsed }
    return $null
}
