# Dev-only Pester unit tests for Get-AIGovAccountRaiPolicy (issue #60). Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovAccountRaiPolicy.ps1"

    function New-Account([string]$Name) {
        [pscustomobject]@{ id = "/subscriptions/s1/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/$Name"; name = $Name; subscriptionId = 's1' }
    }
}

Describe 'Get-AIGovAccountRaiPolicy' {
    It 'returns the policies with no ReadError, and calls the account raiPolicies endpoint with the given api-version' {
        Mock Invoke-MtAzureRequest { @{ value = @([pscustomobject]@{ name = 'Microsoft.Default' }, [pscustomobject]@{ name = 'Strict' }) } }
        $Row = New-Account 'a1' | Get-AIGovAccountRaiPolicy -ApiVersion '2026-11-15-preview'
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter {
            $RelativeUri -ceq '/subscriptions/s1/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/a1/raiPolicies' -and $ApiVersion -ceq '2026-11-15-preview'
        }
        $Row.Id | Should -BeExactly '/subscriptions/s1/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/a1'
        $Row.Account | Should -Be 'a1'
        $Row.Subscription | Should -Be 's1'
        @($Row.Policies).name | Should -Be @('Microsoft.Default', 'Strict')
        $Row.ReadError | Should -BeNullOrEmpty
    }

    It 'returns no policies and no ReadError for an account with none' {
        Mock Invoke-MtAzureRequest { @{ value = @() } }
        $Row = New-Account 'a1' | Get-AIGovAccountRaiPolicy -ApiVersion '1'
        @($Row.Policies | Where-Object { $null -ne $_ }).Count | Should -Be 0
        $Row.ReadError | Should -BeNullOrEmpty
    }

    It 'sets ReadError to no access on a 401 or 403' {
        Mock Invoke-MtAzureRequest { $null }
        $Row = New-Account 'a1' | Get-AIGovAccountRaiPolicy -ApiVersion '1'
        $Row.ReadError | Should -BeExactly 'no access'
        @($Row.Policies | Where-Object { $null -ne $_ }).Count | Should -Be 0
    }

    It 'sets ReadError to the error text for any other failure' {
        Mock Invoke-MtAzureRequest { @{ error = @{ code = 'InternalServerError'; message = 'Boom' } } }
        $Row = New-Account 'a1' | Get-AIGovAccountRaiPolicy -ApiVersion '1'
        $Row.ReadError | Should -BeLikeExactly 'Azure list request failed:*InternalServerError Boom'
    }

    It 'returns one row per account, piped or passed, and keeps reading after one fails' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match '/accounts/bad/') { throw 'boom' }
            @{ value = @([pscustomobject]@{ name = 'Strict' }) }
        }
        $Piped = @((New-Account 'good'), (New-Account 'bad') | Get-AIGovAccountRaiPolicy -ApiVersion '1')
        $Passed = @(Get-AIGovAccountRaiPolicy -Account @((New-Account 'good'), (New-Account 'bad')) -ApiVersion '1')
        foreach ($Rows in @(, $Piped) + @(, $Passed)) {
            $Rows.Account | Should -Be @('good', 'bad')
            $Rows[0].ReadError | Should -BeNullOrEmpty
            $Rows[1].ReadError | Should -BeExactly 'boom'
        }
    }
}
