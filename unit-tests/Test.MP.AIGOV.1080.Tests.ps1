BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1080.ps1"

    function Set-AgentRoute {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^users/microsoft\.graph\.agentUser$', @(@{ id = 'u1'; displayName = 'Agent user one' }))
        )
    }
}

Describe 'Test-MPAIGOV1080' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when no agent holds a broad role' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^users/microsoft\.graph\.agentUser$', @())
        )
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Mock Invoke-AIGovAzureList {
            if ($RelativeUri -eq '/providers/Microsoft.Management/managementGroups') { return , @(@{ id = '/providers/Microsoft.Management/managementGroups/mg1'; name = 'mg1' }) }
            return , @(@{ properties = @{ principalId = 'someone-else'; roleDefinitionId = '/x/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'; scope = '/providers/Microsoft.Management/managementGroups/mg1' } })
        }
        Test-MPAIGOV1080 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. No agent identity or agent user holds a broad Azure role' -and $Result -cmatch '\(1 agent\(s\) checked\)\.$' }
    }

    It 'passes without reading Azure when there are no agent identities or agent users' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @())
            , @('^users/microsoft\.graph\.agentUser$', @())
        )
        Mock Invoke-MtAzureResourceGraphRequest { throw 'should not be called' }
        Test-MPAIGOV1080 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. There are no agent identities or agent users.' }
        Should -Invoke Invoke-MtAzureResourceGraphRequest -Times 0
    }

    It 'fails High for an agent user with Contributor on a subscription' {
        Set-AgentRoute
        Mock Invoke-MtAzureResourceGraphRequest { @(@{ principalId = 'u1'; roleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'; scope = '/subscriptions/sub1' }) }
        Mock Invoke-AIGovAzureList { , @() }
        Test-MPAIGOV1080 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -cmatch '^Found 1 broad Azure role assignment' -and $Result -cmatch '\| Agent user one \| Contributor \| /subscriptions/sub1 \|' }
    }

    It 'skips when Resource Graph fails' {
        Set-AgentRoute
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq "Couldn't query Azure Resource Graph for role assignments." -and $null -ne $SkippedError }
    }

    It 'skips as partial when the role assignments of a management group cannot be read' {
        Set-AgentRoute
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Mock Invoke-AIGovAzureList {
            if ($RelativeUri -eq '/providers/Microsoft.Management/managementGroups') { return , @(@{ id = '/providers/Microsoft.Management/managementGroups/mg1'; name = 'mg1' }) }
            return $null
        }
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*role assignments of management group mg1\.$' }
    }

    It 'skips as partial when reading management groups throws' {
        Set-AgentRoute
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Mock Invoke-AIGovAzureList { throw 'Azure list request failed: TooManyRequests' }
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*management group role assignments\.$' }
    }

    It 'still fails when management groups cannot be read, and names them' {
        Set-AgentRoute
        Mock Invoke-MtAzureResourceGraphRequest { @(@{ principalId = 'i1'; roleId = '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9'; scope = '/subscriptions/sub1' }) }
        Mock Invoke-AIGovAzureList { $null }
        Test-MPAIGOV1080 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -cmatch '\| Agent one \| User Access Administrator \|' -and $Result -cmatch "Couldn't read: management groups\. These aren't reflected in this result\.$"
        }
    }

    It 'skips with an error when agent identities fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'fails High for a subscription Owner assignment' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^users/microsoft\.graph\.agentUser$', @())
        )
        Mock Invoke-MtAzureResourceGraphRequest { @(@{ principalId = 'i1'; roleId = '8e3af657-a8ff-443c-a75c-2fe8c4bcb635'; scope = '/subscriptions/sub1' }) }
        Mock Invoke-AIGovAzureList {
            if ($RelativeUri -eq '/providers/Microsoft.Management/managementGroups') { return , @(@{ id = '/providers/Microsoft.Management/managementGroups/mg1'; name = 'mg1' }) }
            return , @(@{ properties = @{ principalId = 'someone-else'; roleDefinitionId = '/x/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'; scope = '/providers/Microsoft.Management/managementGroups/mg1' } })
        }
        Test-MPAIGOV1080 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'Agent one \| Owner \| /subscriptions/sub1' }
        Should -Invoke Invoke-MtAzureResourceGraphRequest -Times 1 -ParameterFilter { $Query -match '\| project id,' -and $Query -match '\| order by id asc' }
    }

    It 'fails for a management group assignment' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^users/microsoft\.graph\.agentUser$', @())
        )
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Mock Invoke-AIGovAzureList {
            if ($RelativeUri -eq '/providers/Microsoft.Management/managementGroups') { return , @(@{ id = '/providers/Microsoft.Management/managementGroups/mg1'; name = 'mg1' }) }
            return , @(@{ properties = @{ principalId = 'i1'; roleDefinitionId = '/x/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'; scope = '/providers/Microsoft.Management/managementGroups/mg1' } })
        }
        Test-MPAIGOV1080 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'managementGroups/mg1' }
    }

    It 'skips when management groups cannot be read and nothing is found' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(@{ id = 'i1'; displayName = 'Agent one' }))
            , @('^users/microsoft\.graph\.agentUser$', @())
        )
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Mock Invoke-AIGovAzureList { $null }
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Partial check: .*couldn't be read: management groups\.$" }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentity\.Read\.All' }
    }
}
