BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1004.ps1"

    # One object of each type, then the sponsor and owner routes the test case needs.
    function Set-Routes([object[]]$Extra) {
        Set-AIGovGraphRoute (@(
                , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'ai1'; displayName = 'Expense agent' }))
                , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'bp1'; displayName = 'Expense principal' }))
                , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'app1'; displayName = 'Expense blueprint' }))
            ) + $Extra)
    }
    $script:User = @{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }
}

Describe 'Test-MPAIGOV1004' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when every object has an owner, and does not need the sponsor reads' {
        Set-Routes @(, @('/owners$', @(@{ id = 'o1' })))
        Test-MPAIGOV1004 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { $RelativeUri -match '/sponsors$' }
    }

    It 'fails Low for one user sponsor and no owner' {
        Set-Routes @(
            , @('/owners$', @())
            , @('/sponsors$', @($User))
        )
        Test-MPAIGOV1004 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Found 3 ' }
    }

    It 'skips as partial when only the agent identity sponsor read is denied and nothing else is found (issue #43)' {
        Set-Routes @(
            , @('/owners$', @())
            , @('agentIdentity/sponsors$', 'throw:403 Forbidden')
            , @('/sponsors$', @($User, @{ '@odata.type' = '#microsoft.graph.user'; id = 'u2' }))
        )
        Test-MPAIGOV1004 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'AgentIdentity\.ReadWrite\.All'
        }
    }

    It 'still checks blueprints and principals when the agent identity sponsor read is denied (issue #43)' {
        Set-Routes @(
            , @('/owners$', @())
            , @('agentIdentity/sponsors$', 'throw:403 Forbidden')
            , @('/sponsors$', @($User))
        )
        Test-MPAIGOV1004 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 2 ' -and $Result -match 'sponsors of 1 agent identit' }
    }

    It 'skips NotAuthorized when a blueprint sponsor read is denied' {
        Set-Routes @(
            , @('/owners$', @())
            , @('/sponsors$', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1004 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'does not flag a single group sponsor (issue #44)' {
        Set-Routes @(
            , @('/owners$', @())
            , @('/sponsors$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1' }))
        )
        Test-MPAIGOV1004 | Should -Be $true
    }
}
