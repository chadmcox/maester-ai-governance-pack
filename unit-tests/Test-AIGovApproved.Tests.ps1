# Dev-only Pester unit tests for Test-AIGovApproved (issue #60). More cases are in
# Test.MP.AIGOV.Helpers.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
}

Describe 'Test-AIGovApproved' {
    It 'matches a single-character wildcard' {
        Test-AIGovApproved -Value 'app1' -Approved 'app?' | Should -BeTrue
        Test-AIGovApproved -Value 'app12' -Approved 'app?' | Should -BeFalse
    }

    It 'ignores blank entries next to real ones' {
        Test-AIGovApproved -Value 'User.Read' -Approved '', '  ', 'User.*' | Should -BeTrue
        Test-AIGovApproved -Value 'Mail.Read' -Approved '', '  ', 'User.*' | Should -BeFalse
    }

    It 'does not approve a null value against a specific entry' {
        Test-AIGovApproved -Value $null -Approved 'User.Read' | Should -BeFalse
    }
}
