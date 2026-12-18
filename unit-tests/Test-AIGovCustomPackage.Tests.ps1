BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
}

Describe 'Test-AIGovCustomPackage' {
    It 'treats the microsoft type as built by Microsoft' {
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ type = 'microsoft'; publisher = 'Contoso' }) | Should -BeFalse
    }

    It 'uses the type, not the publisher, when both are set' {
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ type = 'lineOfBusiness'; publisher = 'Microsoft Corporation' }) | Should -BeTrue
    }

    It 'treats every publisher as custom when the Microsoft publisher list is empty' {
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ publisher = 'Microsoft Corporation' }) -MicrosoftPublisher @() | Should -BeTrue
    }
}
