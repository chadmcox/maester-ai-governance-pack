BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovTenantPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1087.ps1"

    $script:Agent = @{ id = 'p1'; displayName = 'HR agent'; type = 'custom'; availableTo = 'allowedForAll'; isBlocked = $false }
    $script:Lob = @{ id = 'p5'; displayName = 'Org app'; type = 'lob'; availableTo = 'allowedForAll'; isBlocked = $false }

    function New-Owner([string]$Id, [string]$Type = 'user') { @{ resourceId = $Id; resourceType = $Type } }

    function Set-LobRoute([object[]]$Packages, [object[]]$Routes) {
        Set-AIGovGraphRoute (@(
                , @('^copilot/admin/catalog/packages$', @(), 'elementTypes')
                , @('^copilot/admin/catalog/packages$', $Packages)
            ) + $Routes)
    }
}

# Issue: Microsoft documents packageType as microsoft, external, shared or custom. On a test tenant every lob
# package returned an empty owners list, so an empty list on a lob package isn't a finding.
Describe 'Test-MPAIGOV1087 (lob and other undocumented package types)' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'does not report a lob package with no owners listed, and names it in a passing result' {
        Set-LobRoute @($Agent, $Lob) @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @((New-Owner 'u1')) })
            , @('^copilot/admin/catalog/packages/p5$', @{ id = 'p5'; owners = @() })
            , @('^users/u1$', @{ id = 'u1'; accountEnabled = $true })
        )
        Test-MPAIGOV1087 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match '^Well done\. All 1 tenant-built' -and $Result -match "Org app" -and $Result -match "weren't judged"
        }
    }

    It 'still fails a lob package whose listed owners are all disabled or deleted' {
        Set-LobRoute @($Lob) @(
            , @('^copilot/admin/catalog/packages/p5$', @{ id = 'p5'; owners = @((New-Owner 'u2')) })
            , @('^users/u2$', @{ id = 'u2'; accountEnabled = $false })
        )
        Test-MPAIGOV1087 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Org app .* every owner is disabled or deleted'
        }
    }

    It 'still fails a custom package with no owner listed next to an unjudged lob package' {
        Set-LobRoute @($Agent, $Lob) @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @() })
            , @('^copilot/admin/catalog/packages/p5$', @{ id = 'p5'; owners = @() })
        )
        Test-MPAIGOV1087 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'HR agent .* no owner listed' -and $Result -notmatch 'Org app \|'
        }
    }

    It 'skips when the only packages in scope are lob packages with no owners listed' {
        Set-LobRoute @($Lob) @(
            , @('^copilot/admin/catalog/packages/p5$', @{ id = 'p5'; owners = @() })
        )
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'No package could be judged' -and $SkippedCustomReason -match 'Org app'
        }
    }
}
