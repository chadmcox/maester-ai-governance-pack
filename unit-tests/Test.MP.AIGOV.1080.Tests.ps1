BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1080.ps1"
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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1080 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
