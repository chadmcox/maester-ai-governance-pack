# Dev-only Pester unit tests for Invoke-AIGovAzureList paging and denial (issue #60). More cases are in
# Test.MP.AIGOV.1046-1048.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
}

Describe 'Invoke-AIGovAzureList' {
    It 'keeps every nextLink query parameter except its api-version, and follows the nextLink path' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -eq '/x' -and $ApiVersion -eq '1') {
                return @{ value = @('a'); nextLink = 'https://management.azure.com/y/page2?$top=5&api-version=9&$skiptoken=abc' }
            }
            if ($RelativeUri -eq '/y/page2' -and $ApiVersion -ceq '1&$top=5&$skiptoken=abc') { return @{ value = @('b') } }
            throw "Unexpected call: $RelativeUri $ApiVersion"
        }
        $Items = Invoke-AIGovAzureList -RelativeUri '/x' -ApiVersion '1'
        $Items | Should -Be @('a', 'b')
        Should -Invoke Invoke-MtAzureRequest -Times 2 -Exactly
    }

    It 'continues past an empty page that has a nextLink and drops null items' {
        Mock Invoke-MtAzureRequest {
            if ($ApiVersion -eq '1') { return @{ value = @(); nextLink = 'https://management.azure.com/x?api-version=1&$skiptoken=2' } }
            @{ value = @($null, 'c', $null) }
        }
        $Items = Invoke-AIGovAzureList -RelativeUri '/x' -ApiVersion '1'
        @($Items).Count | Should -Be 1
        $Items[0] | Should -Be 'c'
    }

    It 'returns $null after one call when the first page is denied' {
        Mock Invoke-MtAzureRequest { $null }
        $null -eq (Invoke-AIGovAzureList -RelativeUri '/x' -ApiVersion '1') | Should -BeTrue
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly
    }

    It 'returns $null, not the pages already read, when the third page is denied' {
        Mock Invoke-MtAzureRequest {
            if ($ApiVersion -eq '1') { return @{ value = @('a'); nextLink = 'https://management.azure.com/x?api-version=1&$skiptoken=2' } }
            if ($ApiVersion -eq '1&$skiptoken=2') { return @{ value = @('b'); nextLink = 'https://management.azure.com/x?api-version=1&$skiptoken=3' } }
            $null
        }
        $null -eq (Invoke-AIGovAzureList -RelativeUri '/x' -ApiVersion '1') | Should -BeTrue
        Should -Invoke Invoke-MtAzureRequest -Times 3 -Exactly
    }

    It 'returns a single item as a one-item array' {
        Mock Invoke-MtAzureRequest { @{ value = @('only') } }
        $Items = Invoke-AIGovAzureList -RelativeUri '/x' -ApiVersion '1'
        , $Items | Should -BeOfType [object[]]
        $Items.Count | Should -Be 1
    }

    It 'names the path, error code and message when a response has no value' {
        Mock Invoke-MtAzureRequest { @{ error = @{ code = 'ResourceNotFound'; message = 'Gone' } } }
        { Invoke-AIGovAzureList -RelativeUri '/x/deployments' -ApiVersion '1' } | Should -Throw -ExpectedMessage 'Azure list request failed: /x/deployments ResourceNotFound Gone'
    }
}
