# Dev-only Pester unit tests for Get-AIGovAzureAiDeployment (issue #60). More cases are in
# Test.MP.AIGOV.1046-1048.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovAzureAiDeployment.ps1"

    $script:Account = @{ id = '/subscriptions/s1/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/a1'; name = 'a1'; subscriptionId = 's1'; resourceGroup = 'rg'; kind = 'AIServices' }
}

Describe 'Get-AIGovAzureAiDeployment' {
    It 'reads the account deployments endpoint and copies the account into each row' {
        Mock Invoke-MtAzureRequest {
            @{ value = @(
                    @{ name = 'd1'; properties = @{ model = @{ name = 'gpt-4.1'; version = '2025-04-14'; format = 'OpenAI'; publisher = 'OpenAI' }; raiPolicyName = 'Strict' } }
                    @{ name = 'd2'; properties = @{ model = @{ name = 'Phi-4'; version = '7'; format = 'Microsoft'; publisher = 'Microsoft' } } }
                ) }
        }
        $Rows = @($script:Account | Get-AIGovAzureAiDeployment)
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter {
            $RelativeUri -ceq '/subscriptions/s1/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/a1/deployments' -and $ApiVersion -eq '2024-10-01'
        }
        $Rows.Count | Should -Be 2
        $Rows[0].Account | Should -Be 'a1'
        $Rows[0].Kind | Should -Be 'AIServices'
        $Rows[0].Subscription | Should -Be 's1'
        $Rows[0].'Resource group' | Should -Be 'rg'
        $Rows[0].Format | Should -Be 'OpenAI'
        $Rows[0].Publisher | Should -Be 'OpenAI'
        $Rows[1].Deployment | Should -Be 'd2'
        $Rows[1].RaiPolicy | Should -Be ''
        $Rows[1].ReadError | Should -BeNullOrEmpty
    }

    It 'returns no row for an account with no deployments' {
        Mock Invoke-MtAzureRequest { @{ value = @() } }
        @($script:Account | Get-AIGovAzureAiDeployment).Count | Should -Be 0
    }

    It 'returns one ReadError row with the error text when the read fails' {
        Mock Invoke-MtAzureRequest { @{ error = @{ code = 'TooManyRequests'; message = 'Throttled' } } }
        $Rows = @($script:Account | Get-AIGovAzureAiDeployment)
        $Rows.Count | Should -Be 1
        $Rows[0].Deployment | Should -BeNullOrEmpty
        $Rows[0].ReadError | Should -BeLikeExactly "couldn't read the deployments: Azure list request failed:*TooManyRequests Throttled"
        $Rows[0].Account | Should -Be 'a1'
    }

    It 'says no access when the read is denied' {
        Mock Invoke-MtAzureRequest { $null }
        $Rows = @($script:Account | Get-AIGovAzureAiDeployment)
        $Rows.Count | Should -Be 1
        $Rows[0].ReadError | Should -BeExactly 'no access to the deployments'
    }
}
