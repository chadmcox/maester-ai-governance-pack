# Dev-only Pester unit tests for Get-AIGovAzureAiAccount (issue #60). Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovAzureAiAccount.ps1"
}

Describe 'Get-AIGovAzureAiAccount' {
    It 'asks Resource Graph for OpenAI and AIServices accounts only, and drops null rows' {
        Mock Invoke-MtAzureResourceGraphRequest { @([pscustomobject]@{ id = 'a1'; name = 'a1' }, $null, [pscustomobject]@{ id = 'a2'; name = 'a2' }) }
        $Accounts = Get-AIGovAzureAiAccount
        @($Accounts).name | Should -Be @('a1', 'a2')
        Should -Invoke Invoke-MtAzureResourceGraphRequest -Times 1 -Exactly -ParameterFilter {
            $Query -cmatch "type =~ 'microsoft\.cognitiveservices/accounts'" -and $Query -cmatch "kind in~ \('OpenAI', 'AIServices'\)" -and
            $Query -cmatch '\| project id, name, subscriptionId, resourceGroup, kind'
        }
    }

    It 'returns nothing when no account is visible' {
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        @(Get-AIGovAzureAiAccount).Count | Should -Be 0
    }

    It 'leaves a Resource Graph error to the caller' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        { Get-AIGovAzureAiAccount } | Should -Throw -ExpectedMessage 'not connected'
    }
}
