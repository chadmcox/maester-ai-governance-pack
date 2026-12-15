# Dev-only Pester unit tests for Test-MPAIGOV1007. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1007.ps1"

    function Set-TypeRoute([string]$Type) {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Agent'; type = $Type; publisher = 'Vendor'; elementTypes = @('DeclarativeCopilots'); availableTo = 'allowedForAll' }))
        )
    }
}

Describe 'Test-MPAIGOV1007 package types' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'passes for the Microsoft type <Type>' -ForEach @(@{ Type = 'microsoft' }, @{ Type = 'firstParty' }) {
        Set-TypeRoute $Type
        Test-MPAIGOV1007 | Should -BeTrue
    }

    It 'fails High for the documented type <Type>' -ForEach @(@{ Type = 'external' }, @{ Type = 'shared' }, @{ Type = 'custom' }) {
        Set-TypeRoute $Type
        Test-MPAIGOV1007 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'p1 \| Agent \| Vendor' }
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw '403 Forbidden' }
        Test-MPAIGOV1007 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
