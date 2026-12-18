BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1076.ps1"
}

Describe 'Test-MPAIGOV1076' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes at or under the limit' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; agentIdentityBlueprintId = 'a1' }, @{ id = 'i2'; agentIdentityBlueprintId = 'a1' }))
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ appId = 'a1'; displayName = 'Shared blueprint' }))
        )
        Test-MPAIGOV1076 -MaxIdentitiesPerBlueprint 2 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. No blueprint has more than 2 agent identities (2 identities checked).' }
    }

    It 'fails for a blueprint that is not registered in this tenant, and ignores identities with no blueprint' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; agentIdentityBlueprintId = 'ext' }, @{ id = 'i2'; agentIdentityBlueprintId = 'ext' }, @{ id = 'i3' }, @{ id = 'i4' }))
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @())
        )
        Test-MPAIGOV1076 -MaxIdentitiesPerBlueprint 1 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -cmatch '^Found 1 blueprint\(s\) with more than 1 agent identities' -and $Result -cmatch '\| \(not registered in this tenant\) \| ext \| 2 \|'
        }
    }

    It 'skips with an error when the blueprints fail for another reason' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; agentIdentityBlueprintId = 'a1' }))
            , @('.', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1076 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'fails Medium over the limit' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; agentIdentityBlueprintId = 'a1' }, @{ id = 'i2'; agentIdentityBlueprintId = 'a1' }))
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ appId = 'a1'; displayName = 'Shared blueprint' }))
        )
        Test-MPAIGOV1076 -MaxIdentitiesPerBlueprint 1 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Shared blueprint \| a1 \| 2' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1076 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentity\.Read\.All' }
    }
}
