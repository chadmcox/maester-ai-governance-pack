# Dev-only Pester unit tests for ConvertTo-AIGovUtcDate (issue #60). More cases are in
# Test.MP.AIGOV.Helpers.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
}

Describe 'ConvertTo-AIGovUtcDate' {
    It 'converts a local datetime to UTC' {
        $Local = [datetime]::new(2026, 6, 1, 12, 0, 0, [System.DateTimeKind]::Local)
        $Utc = ConvertTo-AIGovUtcDate -Value $Local
        $Utc.Kind | Should -Be ([System.DateTimeKind]::Utc)
        $Utc | Should -Be $Local.ToUniversalTime()
    }

    It 'converts a datetimeoffset to UTC and treats year 1 as no date' {
        $Utc = ConvertTo-AIGovUtcDate -Value ([datetimeoffset]::new(2026, 1, 2, 3, 0, 0, [timespan]::FromHours(2)))
        $Utc.Kind | Should -Be ([System.DateTimeKind]::Utc)
        $Utc.ToString('yyyy-MM-ddTHH:mm') | Should -Be '2026-01-02T01:00'
        ConvertTo-AIGovUtcDate -Value ([datetimeoffset]::MinValue) | Should -BeNullOrEmpty
    }

    It 'reads a string offset, and a string with no zone as UTC' {
        (ConvertTo-AIGovUtcDate -Value '2026-01-02T03:00:00+02:00').ToString('yyyy-MM-ddTHH:mm') | Should -Be '2026-01-02T01:00'
        $NoZone = ConvertTo-AIGovUtcDate -Value '2026-01-02 03:00'
        $NoZone.Kind | Should -Be ([System.DateTimeKind]::Utc)
        $NoZone.Hour | Should -Be 3
    }

    It 'returns nothing for blank text' {
        ConvertTo-AIGovUtcDate -Value '   ' | Should -BeNullOrEmpty
    }
}
