BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Test-AIGovHighImpactScope.ps1"
}

Describe 'Test-AIGovHighImpactScope' {
    It 'treats the signed-in user profile scope User.ReadWrite as low impact (issue #119)' {
        Test-AIGovHighImpactScope -Name 'User.ReadWrite' | Should -Be $false
    }

    It 'treats read-only scopes as low impact' {
        Test-AIGovHighImpactScope -Name 'Mail.Read.All' | Should -Be $false
    }

    It 'treats <Name> as high impact' -ForEach @(
        @{ Name = 'User.ReadWrite.All' }
        @{ Name = 'Directory.ReadWrite.All' }
        @{ Name = 'Group.ReadWrite.All' }
        @{ Name = 'Mail.Send' }
        @{ Name = 'RoleManagement.ReadWrite.Directory' }
        @{ Name = 'Policy.ReadWrite.ConditionalAccess' }
        @{ Name = 'Application.ReadWrite.OwnedBy' }
    ) {
        Test-AIGovHighImpactScope -Name $Name | Should -Be $true
    }

    It 'treats <Name> as high impact (issue #60)' -ForEach @(
        @{ Name = 'Mail.ReadWrite' }
        @{ Name = 'Sites.FullControl.All' }
        @{ Name = 'Directory.AccessAsUser.All' }
        @{ Name = 'full_access_as_app' }
        @{ Name = 'Tasks.ReadWrite.All' }
        @{ Name = 'Organization.ReadWrite.All' }
        @{ Name = 'AppRoleAssignment.ReadWrite.All' }
        @{ Name = 'RoleEligibilitySchedule.ReadWrite.Directory' }
        @{ Name = 'PrivilegedAccess.ReadWrite.AzureADGroup' }
        @{ Name = 'mail.send' }
    ) {
        Test-AIGovHighImpactScope -Name $Name | Should -Be $true
    }

    It 'treats <Name> as low impact (issue #60)' -ForEach @(
        @{ Name = 'Tasks.ReadWrite' }
        @{ Name = 'Calendars.ReadWrite' }
        @{ Name = 'Mail.Send.Shared' }
        @{ Name = 'Mail.ReadBasic' }
        @{ Name = 'Sites.Read.All' }
    ) {
        Test-AIGovHighImpactScope -Name $Name | Should -Be $false
    }
}
