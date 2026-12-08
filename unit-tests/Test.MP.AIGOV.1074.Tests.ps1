BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1074.ps1"
}

Describe 'Test-MPAIGOV1074' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes for an enabled member with a passkey' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @())
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^users/u1$', @{ id = 'u1'; userPrincipalName = '<owner UPN>'; accountEnabled = $true; userType = 'Member' })
            , @('^reports/authenticationMethods/userRegistrationDetails/u1$', @{ methodsRegistered = @('passKeyDeviceBound') })
        )
        Test-MPAIGOV1074 | Should -Be $true
    }

    It 'fails High for a guest without a phishing-resistant method' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @())
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^users/u1$', @{ id = 'u1'; userPrincipalName = '<owner UPN>'; accountEnabled = $true; userType = 'Guest' })
            , @('^reports/authenticationMethods/userRegistrationDetails/u1$', @{ methodsRegistered = @('mobilePhone') })
        )
        Test-MPAIGOV1074 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'guest; no phishing-resistant method registered' }
    }

    It 'skips when registration details cannot be read and nothing else is wrong' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @())
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^users/u1$', @{ id = 'u1'; userPrincipalName = '<owner UPN>'; accountEnabled = $true; userType = 'Member' })
            , @('^reports/authenticationMethods/userRegistrationDetails/u1$', 'throw:500 boom')
        )
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
