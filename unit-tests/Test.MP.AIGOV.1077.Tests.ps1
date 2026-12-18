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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. None of the 1 agent identity blueprint(s) lists an unapproved high-impact inheritable scope.' }
    }

    It 'skips as partial when the inheritable permissions of a blueprint cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }, @{ id = 'b2'; displayName = 'Blueprint two' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('User.Read') } }))
            , @('^applications/b2/', 'throw:503 Service Unavailable')
        )
        Test-MPAIGOV1077 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*inheritable permissions of Blueprint two\.$' }
    }

    It 'still fails when another blueprint cannot be read, and names it' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }, @{ id = 'b2'; displayName = 'Blueprint two' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('Mail.Send') } }))
            , @('^applications/b2/', 'throw:503 Service Unavailable')
        )
        Test-MPAIGOV1077 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -cmatch '^Found 1 blueprint permission entry' -and $Result -cmatch "Couldn't read: inheritable permissions of Blueprint two\. These aren't reflected in this result\.$"
        }
    }

    It 'skips with an error when the blueprints fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1077 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentityBlueprint\.Read\.All' }
    }

    It 'passes for an inheritable User.ReadWrite, the signed-in user profile scope (issue #119)' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/inheritablePermissions$', @(@{ resourceAppId = 'res-app'; inheritableScopes = @{ kind = 'enumerated'; scopes = @('User.ReadWrite') } }))
        )
        Test-MPAIGOV1077 | Should -Be $true
    }
}
