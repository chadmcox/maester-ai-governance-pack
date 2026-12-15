BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1079.ps1"
}

Describe 'Test-MPAIGOV1079' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'skips when there is no approved list and no role-assignable group' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1'; displayName = 'Sales data'; isAssignableToRole = $null }))
        )
        Test-MPAIGOV1079 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }

    It 'passes when the group is approved' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1'; displayName = 'Sales data'; isAssignableToRole = $null }))
        )
        Test-MPAIGOV1079 -ApprovedGroups 'g1' | Should -Be $true
    }

    It 'fails Medium for an unapproved group' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1'; displayName = 'Sales data'; isAssignableToRole = $null }))
        )
        Test-MPAIGOV1079 -ApprovedGroups 'other' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' }
    }

    It 'fails High for a role-assignable group even if approved' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1'; displayName = 'Sales data'; isAssignableToRole = $true }))
        )
        Test-MPAIGOV1079 -ApprovedGroups 'g1' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1079 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'warns when a group is approved only by display name (issue #96)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1'; displayName = 'Sales data' }))
        )
        Test-MPAIGOV1079 -ApprovedGroups 'Sales data' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'approved by group display name' }
    }

    It 'does not let a group named like an approved group ID match it (issue #96)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g2'; displayName = '22222222-2222-2222-2222-222222222222' }))
        )
        Test-MPAIGOV1079 -ApprovedGroups '22222222-2222-2222-2222-222222222222' | Should -Be $false
    }
}
