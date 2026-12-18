BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"

    function New-ErrorRecord([string]$Message) {
        [System.Management.Automation.ErrorRecord]::new([System.Exception]::new($Message), 'x', 'NotSpecified', $null)
    }
}

Describe 'Test-AIGovNotFoundError' {
    It 'recognizes a NotFound error code without a 404 status' {
        Test-AIGovNotFoundError -ErrorRecord (New-ErrorRecord 'Code: ItemNotFound. Message: The item was not found.') | Should -BeTrue
    }

    It 'recognizes Request_ResourceNotFound' {
        Test-AIGovNotFoundError -ErrorRecord (New-ErrorRecord 'Request_ResourceNotFound') | Should -BeTrue
    }

    It 'does not treat a number that only contains 404 as not found' {
        Test-AIGovNotFoundError -ErrorRecord (New-ErrorRecord 'Throttled, retry after 4040 ms') | Should -BeFalse
    }
}
