BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1075.ps1"
}

Describe 'Test-MPAIGOV1075' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'skips and lists the credentials when no approved list is set' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one'; appId = 'a1' }))
            , @('^applications/b1/federatedIdentityCredentials$', @(@{ name = 'f1'; issuer = 'https://issuer.example'; subject = 'system:serviceaccount:ns:agent'; audiences = @('api://AzureADTokenExchange') }))
        )
        Test-MPAIGOV1075 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $Result -match 'issuer\.example' }
    }

    It 'passes when the credential is approved' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one'; appId = 'a1' }))
            , @('^applications/b1/federatedIdentityCredentials$', @(@{ name = 'f1'; issuer = 'https://issuer.example'; subject = 'system:serviceaccount:ns:agent'; audiences = @('api://AzureADTokenExchange') }))
        )
        Test-MPAIGOV1075 -ApprovedCredentials 'https://issuer.example|system:serviceaccount:ns:*' | Should -Be $true
    }

    It 'fails High when the credential is not approved' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one'; appId = 'a1' }))
            , @('^applications/b1/federatedIdentityCredentials$', @(@{ name = 'f1'; issuer = 'https://issuer.example'; subject = 'system:serviceaccount:ns:agent'; audiences = @('api://AzureADTokenExchange') }))
        )
        Test-MPAIGOV1075 -ApprovedCredentials 'https://other.example|*' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1075 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
