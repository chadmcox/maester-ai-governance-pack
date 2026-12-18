BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1075.ps1"

    # Two blueprints; b1 has one federated credential. Extra routes come first and win.
    function Set-FicRoute([object[]]$Extra = @(), [string[]]$Audiences = @('api://AzureADTokenExchange')) {
        Set-AIGovGraphRoute ($Extra + @(
                , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one'; appId = 'a1' }, @{ id = 'b2'; displayName = 'Blueprint two'; appId = 'a2' }))
                , @('^applications/b1/federatedIdentityCredentials$', @(@{ name = 'f1'; issuer = 'https://issuer.example'; subject = 'system:serviceaccount:ns:agent'; audiences = $Audiences }))
                , @('^applications/b2/federatedIdentityCredentials$', @())
            ))
    }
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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No approved list is set' -and $Result -match 'issuer\.example' }
    }

    It 'passes when the credential is approved' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one'; appId = 'a1' }))
            , @('^applications/b1/federatedIdentityCredentials$', @(@{ name = 'f1'; issuer = 'https://issuer.example'; subject = 'system:serviceaccount:ns:agent'; audiences = @('api://AzureADTokenExchange') }))
        )
        Test-MPAIGOV1075 -ApprovedCredentials 'https://issuer.example|system:serviceaccount:ns:*' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. All 1 federated credential(s) on 1 agent identity blueprint(s) are approved.' }
    }

    It 'passes when no blueprint has a federated credential, even without an approved list' {
        Set-FicRoute -Extra @(, @('^applications/b1/federatedIdentityCredentials$', @()))
        Test-MPAIGOV1075 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 0 federated credential\(s\) on 2 agent identity blueprint\(s\)' }
    }

    It 'fails High for an approved credential with an unexpected audience' {
        Set-FicRoute -Audiences @('api://AzureADTokenExchange', 'api://other')
        Test-MPAIGOV1075 -ApprovedCredentials 'https://issuer.example|*' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -cmatch '^Found 1 of 1 federated credential' -and $Result -cmatch 'api://other' }
    }

    It 'still fails when another blueprint cannot be read, and names it' {
        Set-FicRoute -Extra @(, @('^applications/b2/federatedIdentityCredentials$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1075 -ApprovedCredentials 'https://other.example|*' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -cmatch "Couldn't read: federated credentials of Blueprint two\. These aren't reflected in this result\.$" }
    }

    It 'skips as partial when a blueprint cannot be read and the rest are approved' {
        Set-FicRoute -Extra @(, @('^applications/b2/federatedIdentityCredentials$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1075 -ApprovedCredentials 'https://issuer.example|*' | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*federated credentials of Blueprint two\.$' }
    }

    It 'skips with an error when the blueprints fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1075 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'fails High when the credential is not approved' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one'; appId = 'a1' }))
            , @('^applications/b1/federatedIdentityCredentials$', @(@{ name = 'f1'; issuer = 'https://issuer.example'; subject = 'system:serviceaccount:ns:agent'; audiences = @('api://AzureADTokenExchange') }))
        )
        Test-MPAIGOV1075 -ApprovedCredentials 'https://other.example|*' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -cmatch '^Found 1 of 1 federated credential' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1075 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentityBlueprint\.Read\.All' }
    }
}
