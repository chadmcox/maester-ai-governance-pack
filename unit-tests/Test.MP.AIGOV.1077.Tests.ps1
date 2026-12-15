BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovHighImpactScope.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1077.ps1"
}

Describe 'Test-MPAIGOV1077' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes for low-impact scopes' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('User.Read') } }))
        )
        Test-MPAIGOV1077 | Should -Be $true
    }

    It 'fails High for a high-impact scope' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('User.Read', 'Mail.Send') } }))
        )
        Test-MPAIGOV1077 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'Mail\.Send' }
    }

    It 'passes when the scope is approved' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('Mail.Send') } }))
        )
        Test-MPAIGOV1077 -ApprovedScopes 'Mail.Send' | Should -Be $true
    }

    It 'leaves allAllowed entries to MT.1211' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'allAllowed'; scopes = @() } }))
        )
        Test-MPAIGOV1077 | Should -Be $true
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1077 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'passes for an inheritable User.ReadWrite, the signed-in user profile scope (issue #119)' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('User.ReadWrite') } }))
        )
        Test-MPAIGOV1077 | Should -Be $true
    }
}
