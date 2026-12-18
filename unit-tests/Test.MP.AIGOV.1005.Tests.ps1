BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1005.ps1"

    $script:Known = '33333333-3333-3333-3333-333333333333'
}

Describe 'Test-MPAIGOV1005' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }
    It 'says the pass is based on tags and counts the known app IDs (issue #69)' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals', @()))
        Test-MPAIGOV1005 -KnownAgentAppIds $Known | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'agent tag' -and $Result -match '1 app ID' }
    }


    It 'passes when no tagged service principal is found' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals', @())
        )
        Test-MPAIGOV1005 | Should -Be $true
    }

    It 'fails Medium for a known agent app that is a plain service principal' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @(@{ id = 'sp1'; appId = $Known; displayName = 'Home grown agent' }), '^appId eq')
            , @('^servicePrincipals', @())
        )
        Test-MPAIGOV1005 -KnownAgentAppIds $Known | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Home grown agent' }
    }

    It 'passes when the known agent app is an agent identity' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'sp1' }))
            , @('^servicePrincipals$', @(@{ id = 'sp1'; appId = $Known; displayName = 'Agent' }), '^appId eq')
            , @('^servicePrincipals', @())
        )
        Test-MPAIGOV1005 -KnownAgentAppIds $Known | Should -Be $true
    }

    It 'fails Info for a tagged classic agent when no known app ID matches' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @(@{ id = 'sp2'; appId = 'app2'; displayName = 'Classic agent'; tags = @('AgenticApp') }), '^tags/any')
            , @('^servicePrincipals', @())
        )
        Test-MPAIGOV1005 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Info' -and $Result -cmatch '^Found 1 service principal\(s\)' -and
            $Result -cmatch '\| sp2 \| app2 \| Classic agent \|' -and $Result -cnotmatch 'are on AIGOV\.KnownAgentAppIds'
        }
    }
}
