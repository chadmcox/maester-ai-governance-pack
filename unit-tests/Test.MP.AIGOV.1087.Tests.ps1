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
    $script:Tool = @{ id = 'p2'; displayName = 'Stock server'; type = 'shared'; availableTo = 'allowedForSome'; isBlocked = $false }
    $script:Vendor = @{ id = 'p3'; displayName = 'Vendor agent'; type = 'external'; availableTo = 'allowedForAll'; isBlocked = $false }
    $script:Blocked = @{ id = 'p4'; displayName = 'Old agent'; type = 'custom'; availableTo = 'allowedForAll'; isBlocked = $true }

    function New-Owner([string]$Id, [string]$Type = 'user') { @{ resourceId = $Id; resourceType = $Type } }

    # Routes after the two catalog calls: package details, then users and groups.
    function Set-OwnerRoute([object[]]$Routes) {
        Set-AIGovGraphRoute (@(
                , @('^copilot/admin/catalog/packages$', @($Tool), 'elementTypes')
                , @('^copilot/admin/catalog/packages$', @($Agent, $Vendor, $Blocked))
            ) + $Routes)
    }
}

Describe 'Test-MPAIGOV1087' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when every reachable tenant-built package has an enabled user or an existing group owner' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @((New-Owner 'u1')) })
            , @('^copilot/admin/catalog/packages/p2$', @{ id = 'p2'; owners = @((New-Owner 'u2'), (New-Owner 'g1' 'group')) })
            , @('^users/u1$', @{ id = 'u1'; accountEnabled = $true })
            , @('^users/u2$', @{ id = 'u2'; accountEnabled = $false })
            , @('^groups/g1$', @{ id = 'g1' })
        )
        Test-MPAIGOV1087 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'All 2 tenant-built' -and $Result -match '1 tenant-built package\(s\) that are blocked' }
        # The vendor package and the blocked package are never read in detail.
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { $RelativeUri[0] -match 'packages/p[34]$' }
    }

    It 'fails Medium for no owner listed and for disabled or deleted owners' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @() })
            , @('^copilot/admin/catalog/packages/p2$', @{ id = 'p2'; owners = @((New-Owner 'u2'), (New-Owner 'u9'), (New-Owner 'g9' 'group')) })
            , @('^users/u2$', @{ id = 'u2'; accountEnabled = $false })
            , @('^users/u9$', 'throw:Response status code does not indicate success: 404 (Not Found).')
            , @('^groups/g9$', 'throw:Request_ResourceNotFound')
        )
        Test-MPAIGOV1087 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'HR agent .* no owner listed' -and
            $Result -match 'Stock server .* every owner is disabled or deleted' -and $Result -notmatch 'Vendor agent|Old agent'
        }
    }

    It 'skips as not authorized on a 403 from the catalog' {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages$', 'throw:403 Forbidden'))
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read the Copilot package catalog \(403\)" }
    }

    It 'skips with an error when the catalog fails for another reason' {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages$', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'passes when no tenant-built package is in reach' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(), 'elementTypes')
            , @('^copilot/admin/catalog/packages$', @($Vendor, $Blocked))
        )
        Test-MPAIGOV1087 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 0 tenant-built package\(s\)' -and $Result -cmatch '1 tenant-built package\(s\) that are blocked' }
    }

    It 'treats an owner of an unknown type as unread' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @((New-Owner 'sp1' 'servicePrincipal')) })
            , @('^copilot/admin/catalog/packages/p2$', @{ id = 'p2'; owners = @((New-Owner 'u1')) })
            , @('^users/u1$', @{ id = 'u1'; accountEnabled = $true })
        )
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*1 of 2 package\(s\)' }
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'sp1' }
    }

    It 'skips as partial when an owner read fails and nothing else is found' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @((New-Owner 'u1')) })
            , @('^copilot/admin/catalog/packages/p2$', @{ id = 'p2'; owners = @((New-Owner 'u2')) })
            , @('^users/u1$', @{ id = 'u1'; accountEnabled = $true })
            , @('^users/u2$', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: every package that could be read has an active owner, but 1 of 2 package' }
    }

    It 'treats a detail without the owners property as unread, not as no owner' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1' })
            , @('^copilot/admin/catalog/packages/p2$', @{ id = 'p2'; owners = @((New-Owner 'u1')) })
            , @('^users/u1$', @{ id = 'u1'; accountEnabled = $true })
        )
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' }
    }

    It 'skips with an error when no package detail can be read' {
        Set-OwnerRoute @(, @('^copilot/admin/catalog/packages/p\d$', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1087 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $Result -ceq "Couldn't read the owners of any of the 2 tenant-built package(s) users can reach." }
    }

    It 'still fails on a finding when another package read fails, and says so' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @() })
            , @('^copilot/admin/catalog/packages/p2$', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1087 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match "1 of 2 package\(s\) or their owners couldn't be read" }
    }

    It 'reads each owner once across packages' {
        Set-OwnerRoute @(
            , @('^copilot/admin/catalog/packages/p1$', @{ id = 'p1'; owners = @((New-Owner 'u1')) })
            , @('^copilot/admin/catalog/packages/p2$', @{ id = 'p2'; owners = @((New-Owner 'u1')) })
            , @('^users/u1$', @{ id = 'u1'; accountEnabled = $true })
        )
        Test-MPAIGOV1087 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $RelativeUri[0] -eq 'users/u1' }
    }
}
