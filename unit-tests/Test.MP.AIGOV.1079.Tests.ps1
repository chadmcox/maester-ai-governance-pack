BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1079.ps1"

    # Two agent identities: i1 is in one group (and a directory role, which isn't judged), i2 in none. Extra routes come first and win.
    function Set-MemberRoute([object[]]$Extra = @()) {
        Set-AIGovGraphRoute ($Extra + @(
                , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }, @{ id = 'i2'; displayName = 'Agent two' }))
                , @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(
                        @{ '@odata.type' = '#microsoft.graph.group'; id = 'g1'; displayName = 'Sales data' }
                        @{ '@odata.type' = '#microsoft.graph.directoryRole'; id = 'r1'; displayName = 'Some role' }
                    ))
                , @('^servicePrincipals/i2/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @())
            ))
    }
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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No approved list is set' -and $Result -cmatch 'none role-assignable' }
    }

    It 'passes and ignores directory roles when every group is approved' {
        Set-MemberRoute
        Test-MPAIGOV1079 -ApprovedGroups 'g1' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. All 1 group membership(s) of 2 agent identities are approved.' }
    }

    It 'passes when no agent identity is in a group, even without an approved list' {
        Set-MemberRoute -Extra @(, @('^servicePrincipals/i1/', @()))
        Test-MPAIGOV1079 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 0 group membership\(s\) of 2 agent identities' }
    }

    It 'skips as partial when the memberships of an identity cannot be read' {
        Set-MemberRoute -Extra @(, @('^servicePrincipals/i2/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1079 -ApprovedGroups 'g1' | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*memberships of Agent two\.$' }
    }

    It 'skips without an approved list and names what could not be read' {
        Set-MemberRoute -Extra @(, @('^servicePrincipals/i2/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1079 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No approved list is set' -and $Result -cmatch "Couldn't read: memberships of Agent two\."
        }
    }

    It 'still fails Medium when another identity cannot be read, and names it' {
        Set-MemberRoute -Extra @(, @('^servicePrincipals/i2/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1079 -ApprovedGroups 'other' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -cmatch '^Found 1 agent identity group membership' -and $Result -cmatch "Couldn't read: memberships of Agent two\. These aren't reflected in this result\.$"
        }
    }

    It 'skips with an error when agent identities fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1079 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentity\.Read\.All' }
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
