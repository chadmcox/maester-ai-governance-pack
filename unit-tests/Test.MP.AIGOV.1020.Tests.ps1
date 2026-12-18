# Dev-only Pester unit tests for Test-MPAIGOV1020. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1020.ps1"

    function New-Package([string]$Id, [string]$Type = 'thirdParty', [string[]]$Elements = @('DeclarativeAgent'), [bool]$Blocked = $false, [string]$AvailableTo = 'allowedForSome') {
        [pscustomobject]@{ id = $Id; displayName = "Agent $Id name"; type = $Type; elementTypes = $Elements; isBlocked = $Blocked; availableTo = $AvailableTo; lastModifiedDateTime = [datetime]::UtcNow.AddDays(-400).ToString('o') }
    }
    function New-Detail([int]$Active = 0, [object]$LastUsedDaysAgo = $null, [int]$ModifiedDaysAgo = 400) {
        [pscustomobject]@{
            activeUsers = $Active
            lastUsedDateTime = if ($null -ne $LastUsedDaysAgo) { [datetime]::UtcNow.AddDays(-[int]$LastUsedDaysAgo).ToString('o') } else { $null }
            lastModifiedDateTime = [datetime]::UtcNow.AddDays(-$ModifiedDaysAgo).ToString('o')
        }
    }
}

Describe 'Test-MPAIGOV1020' {
    BeforeEach { Mock Add-MtTestResultDetail { } }
    It 'skips as partial when an unused package has no modification date (issue #69)' {
        $Package = New-Package 'p1'
        $Package.lastModifiedDateTime = $null
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($Package))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ activeUsers = 0; lastUsedDateTime = $null })
        )
        Test-MPAIGOV1020 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'lastModifiedDateTime' -and
            $SkippedCustomReason -cmatch '^Partial check: nothing was found in what could be read, but not everything could be read\. 1 package\(s\) with no recent use returned no lastModifiedDateTime'
        }
    }


    It 'flags a custom agent never used and not changed in 180 days' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(New-Package 'p1'))
            , @('^copilot/admin/catalog/packages/p1$', (New-Detail))
        )
        Test-MPAIGOV1020 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'p1' -and $Result -match 'Never' }
    }

    It 'passes for packages that are active, recently used or recently changed' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @((New-Package 'a'), (New-Package 'b'), (New-Package 'c')))
            , @('^copilot/admin/catalog/packages/a$', (New-Detail -Active 3))
            , @('^copilot/admin/catalog/packages/b$', (New-Detail -LastUsedDaysAgo 10))
            , @('^copilot/admin/catalog/packages/c$', (New-Detail -ModifiedDaysAgo 5))
        )
        Test-MPAIGOV1020 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Result -ceq 'Well done. Every custom agent or tool people can reach (3) was used or changed in the last 180 days.'
        }
    }

    It 'ignores Microsoft, blocked, available-to-no-one and App-kind packages without reading their details' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(
                    (New-Package 'ms' -Type 'firstParty'), (New-Package 'blk' -Blocked $true), (New-Package 'app' -Elements @('OfficeAddIns')),
                    (New-Package 'none' -AvailableTo 'allowedForNone')))
        )
        Test-MPAIGOV1020 | Should -BeTrue
        # Two list calls (unfiltered and tool types), no detail reads.
        Should -Invoke Invoke-MtGraphRequest -Times 2 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Result -ceq 'Well done. There are no custom or external agents or tools that people can reach in the Copilot catalog to check.'
        }
    }

    It 'does not call a package unused when it returns no usage data, and skips as partial' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(New-Package 'tool' -Elements @('AgentConnectors')))
            , @('^copilot/admin/catalog/packages/tool$', [pscustomobject]@{ lastModifiedDateTime = [datetime]::UtcNow.AddDays(-400).ToString('o') })
        )
        Test-MPAIGOV1020 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check.*return no usage data.*Agent tool name' -and
            $SkippedCustomReason -cmatch '^Partial check: no unused package was found, but not every package could be judged\.'
        }
    }

    It 'fails on the unused agent and notes the package it could not judge' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @((New-Package 'p1'), (New-Package 'tool' -Elements @('AgentConnectors'))))
            , @('^copilot/admin/catalog/packages/p1$', (New-Detail))
            , @('^copilot/admin/catalog/packages/tool$', [pscustomobject]@{ lastModifiedDateTime = [datetime]::UtcNow.AddDays(-400).ToString('o') })
        )
        Test-MPAIGOV1020 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match '^Found 1 custom' -and $Result -match '1 package\(s\) unchanged.*return no usage data' -and $Result -notmatch '\| tool \|'
        }
    }

    It 'passes a recently changed package that returns no usage data' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(New-Package 'tool' -Elements @('AgentConnectors')))
            , @('^copilot/admin/catalog/packages/tool$', [pscustomobject]@{ lastModifiedDateTime = [datetime]::UtcNow.AddDays(-5).ToString('o') })
        )
        Test-MPAIGOV1020 | Should -BeTrue
    }

    It 'honours StaleDays' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(New-Package 'p1'))
            , @('^copilot/admin/catalog/packages/p1$', (New-Detail -LastUsedDaysAgo 100 -ModifiedDaysAgo 100))
        )
        Test-MPAIGOV1020 | Should -BeTrue
        Test-MPAIGOV1020 -StaleDays 90 | Should -BeFalse
    }

    It 'reports unreadable packages and skips when none can be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @((New-Package 'p1'), (New-Package 'p2')))
            , @('^copilot/admin/catalog/packages/p1$', (New-Detail))
            , @('^copilot/admin/catalog/packages/p2$', 'throw:Service unavailable')
        )
        Test-MPAIGOV1020 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "1 package\(s\) couldn't be read" }

        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(New-Package 'p2'))
            , @('^copilot/admin/catalog/packages/p2$', 'throw:Service unavailable')
        )
        Test-MPAIGOV1020 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $SkippedBecause -eq 'Error' -and $Result -ceq "Couldn't read the details of any of the 1 custom package(s)." }
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1020 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
