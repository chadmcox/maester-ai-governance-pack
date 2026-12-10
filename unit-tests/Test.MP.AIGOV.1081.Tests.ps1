BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1081.ps1"
}

Describe 'Test-MPAIGOV1081' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when there are no agent users' {
        Set-AIGovGraphRoute @(
            , @('^users/microsoft\.graph\.agentUser$', @())
        )
        Test-MPAIGOV1081 | Should -Be $true
    }

    It 'skips and lists agent users when no approved list is set' {
        Set-AIGovGraphRoute @(
            , @('^users/microsoft\.graph\.agentUser$', @(@{ id = 'au1'; displayName = 'Agent user one'; userPrincipalName = '<agent UPN>'; accountEnabled = $true; assignedLicenses = @() }))
        )
        Test-MPAIGOV1081 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $Result -match 'Agent user one' }
    }

    It 'passes when the agent user is approved' {
        Set-AIGovGraphRoute @(
            , @('^users/microsoft\.graph\.agentUser$', @(@{ id = 'au1'; displayName = 'Agent user one'; userPrincipalName = '<agent UPN>'; accountEnabled = $true; assignedLicenses = @() }))
        )
        Test-MPAIGOV1081 -ApprovedUsers 'au1' | Should -Be $true
    }

    It 'fails Medium when it is not approved' {
        Set-AIGovGraphRoute @(
            , @('^users/microsoft\.graph\.agentUser$', @(@{ id = 'au1'; displayName = 'Agent user one'; userPrincipalName = '<agent UPN>'; accountEnabled = $true; assignedLicenses = @() }))
        )
        Test-MPAIGOV1081 -ApprovedUsers 'someone' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1081 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
