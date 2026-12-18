BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1003.ps1"

    $script:Catalog = @(
        @{ id = 'p1'; displayName = 'Expense agent' },
        @{ id = 'p2'; displayName = 'HR agent' }
    )
}

Describe 'Test-MPAIGOV1003' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }
    It 'also checks packages that only the tool-type listing returns (issue #69)' {
        Mock Invoke-MtGraphRequest {
            if ($Filter) { return @{ id = 'tool'; displayName = 'Tool only' } }
            if ([string]$RelativeUri -eq 'copilot/admin/catalog/packages') { return @() }
            @{ allowedUsersAndGroups = @(@{ resourceType = 'user'; resourceId = 'u1' }) }
        }
        Test-MPAIGOV1003 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Tool only' }
    }


    It 'passes when every assignment goes through a group' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p\d$', @{ allowedUsersAndGroups = @(@{ resourceType = 'group'; resourceId = 'g1' }) })
        )
        Test-MPAIGOV1003 | Should -Be $true
    }

    It 'fails Low for a direct user assignment' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p1$', @{ acquireUsersAndGroups = @(@{ resourceType = 'user'; resourceId = 'u1' }) })
            , @('^copilot/admin/catalog/packages/p2$', @{ allowedUsersAndGroups = @() })
        )
        Test-MPAIGOV1003 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'p1 \| Expense agent \| 1' }
    }

    It 'skips as a partial check instead of passing when some package reads fail' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p1$', 'throw:429 Too Many Requests')
            , @('^copilot/admin/catalog/packages/p2$', @{ allowedUsersAndGroups = @() })
        )
        Test-MPAIGOV1003 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match '1 of 2 package'
        }
    }

    It 'notes unread packages beside a finding' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p1$', @{ acquireUsersAndGroups = @(@{ resourceType = 'user'; resourceId = 'u1' }) })
            , @('^copilot/admin/catalog/packages/p2$', 'throw:429 Too Many Requests')
        )
        Test-MPAIGOV1003 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "1 of 2 package\(s\) couldn't be read" }
    }

    It 'fails for a user the agent is shared with directly (issue #92)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p1$', @{ sharedWithUsersAndGroups = @(@{ resourceType = 'user'; resourceId = 'u1' }); allowedUsersAndGroups = @(@{ resourceType = 'user'; resourceId = 'u1' }) })
            , @('^copilot/admin/catalog/packages/p2$', @{ allowedUsersAndGroups = @() })
        )
        Test-MPAIGOV1003 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'p1 \| Expense agent \| 1' }
    }

    It 'skips as partial when a detail has none of the audience collections (issue #92)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ id = 'p1' })
            , @('^copilot/admin/catalog/packages/p2$', [pscustomobject]@{ id = 'p2'; allowedUsersAndGroups = @() })
        )
        Test-MPAIGOV1003 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match '^Partial check' }
    }

    It 'ignores direct users on a blocked package (issue #94)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(@{ id = 'p1'; displayName = 'Blocked'; isBlocked = $true }))
        )
        Test-MPAIGOV1003 | Should -Be $true
    }

    It 'skips with an error when no package detail can be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Catalog)
            , @('^copilot/admin/catalog/packages/p\d$', 'throw:429 Too Many Requests')
        )
        Test-MPAIGOV1003 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -ceq "Couldn't read the details of any of the 2 package(s)."
        }
    }
}
