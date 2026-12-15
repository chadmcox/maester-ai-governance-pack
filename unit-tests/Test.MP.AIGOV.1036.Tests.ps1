BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1036.ps1"

    $script:Identities = @(
        @{ id = 'ai1'; displayName = 'Expense agent'; appId = 'x1'; accountEnabled = $true },
        @{ id = 'ai2'; displayName = 'HR agent'; appId = 'x2'; accountEnabled = $true },
        @{ id = 'ai3'; displayName = 'Disabled agent'; appId = 'x3'; accountEnabled = $false }
    )
}

Describe 'Test-MPAIGOV1036' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when every enabled agent has an enabled user or a group sponsor' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('^servicePrincipals/ai1/', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1'; accountEnabled = $true }))
            , @('^servicePrincipals/ai2/', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1' }))
        )
        Test-MPAIGOV1036 | Should -Be $true
    }

    It 'fails Medium for no sponsor and for only disabled sponsors, and ignores disabled agents' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('^servicePrincipals/ai1/', @())
            , @('^servicePrincipals/ai2/', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1'; accountEnabled = $false }))
        )
        Test-MPAIGOV1036 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Expense agent .* no sponsor' -and $Result -match 'HR agent .* every sponsor is disabled' -and $Result -notmatch 'Disabled agent'
        }
    }

    It 'skips with an error when no sponsor list can be read' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('/sponsors$', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1036 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }

    It 'skips as partial when one sponsor read fails and nothing else is found (issue #110)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('^servicePrincipals/ai1/', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1'; accountEnabled = $true }))
            , @('^servicePrincipals/ai2/', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1036 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' }
    }

    It 'still fails on a finding when another sponsor read fails' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('^servicePrincipals/ai1/', @())
            , @('^servicePrincipals/ai2/', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1036 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match "couldn't be read" }
    }

    It 'skips NotAuthorized and names the write permission when every sponsor read is denied (issue #43)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('/sponsors$', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1036 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'AgentIdentity\.ReadWrite\.All' }
    }

    It 'skips as partial when the only sponsor comes back without accountEnabled (issue #44)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('^servicePrincipals/ai1/', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1'; accountEnabled = $null }))
            , @('^servicePrincipals/ai2/', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1' }))
        )
        Test-MPAIGOV1036 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'accountEnabled' }
    }

    It 'still fails on a finding when another sponsor state is unknown, and does not list the unknown one (issue #44)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
            , @('^servicePrincipals/ai1/', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^servicePrincipals/ai2/', @())
        )
        Test-MPAIGOV1036 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'HR agent' -and $Result -notmatch 'Expense agent' -and $Result -match "accountEnabled wasn't returned" }
    }
}
