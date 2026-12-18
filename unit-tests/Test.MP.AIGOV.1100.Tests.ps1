BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1100.ps1"

    function New-Package {
        param(
            [string]$Id, [string]$Class, [string]$Type = 'custom', [string]$Available = 'allowedForAll', [string]$Deployed = 'acquiredForNone',
            [object]$Blocked = $false, [string[]]$Elements = @('DeclarativeCopilots')
        )
        [pscustomobject]@{
            id = $Id; displayName = "Package $Id"; type = $Type; publisher = 'Contoso'; availableTo = $Available; deployedTo = $Deployed
            isBlocked = $Blocked; elementTypes = $Elements; governanceMetadata = $Class
        }
    }

    function Set-Catalog($Packages) {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages$', $Packages))
    }
}

Describe 'Test-MPAIGOV1100' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'fails Medium for reachable tenant-wide Unmanaged packages of any publisher type, and selects governanceMetadata' {
        Set-Catalog @(
            (New-Package 'p1' 'Unmanaged')
            (New-Package 'p2' 'Unmanaged' -Type 'microsoft' -Available 'allowedForSome' -Deployed 'acquiredForAll')
            (New-Package 'p3' 'Unmanaged' -Blocked $true)
            (New-Package 'p4' 'Unmanaged' -Available 'allowedForSome')
            (New-Package 'p5' 'ManagedAgent')
            (New-Package 'p6' $null)
        )
        Test-MPAIGOV1100 | Should -Be $false
        Should -Invoke Invoke-MtGraphRequest -ParameterFilter { $Select -contains 'governanceMetadata' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 package' -and $Result -match '\| p1 \| Package p1 \| Contoso \| custom \| allowedForAll \|' -and
            $Result -match '\| p2 \| Package p2 \| Contoso \| microsoft \|' -and $Result -notmatch 'p3|p4|p5' -and
            $Result -match '1 tenant-wide agent or tool package\(s\) returned no classification'
        }
    }

    It 'passes when no reachable tenant-wide package is Unmanaged and only an app has no classification' {
        Set-Catalog @(
            (New-Package 'p1' 'PromptAgent')
            (New-Package 'p2' 'Unmanaged' -Available 'allowedForNone' -Deployed 'acquiredForNone')
            (New-Package 'p3' $null -Elements @('OfficeAddIns'))
        )
        Test-MPAIGOV1100 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $null -eq $Severity -and $Result -match 'None of the 2 tenant-wide' }
    }

    It 'passes when no package is tenant-wide' {
        Set-Catalog @((New-Package 'p1' 'Unmanaged' -Available 'allowedForSome'))
        Test-MPAIGOV1100 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No package that users can reach' }
    }

    It 'passes when the catalog is empty' {
        Set-Catalog @()
        Test-MPAIGOV1100 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'returned no packages' }
    }

    It 'skips when no package returns a classification' {
        Set-Catalog @((New-Package 'p1' $null), (New-Package 'p2' ''))
        Test-MPAIGOV1100 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'None of the 2 packages' }
    }

    It 'skips as a partial check when a tenant-wide agent package has no classification and nothing is found' {
        Set-Catalog @((New-Package 'p1' 'HostedAgent'), (New-Package 'p2' $null -Elements @('AgentConnectors')))
        Test-MPAIGOV1100 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' }
    }

    It 'skips as not authorized on a 403' {
        Set-Catalog 'throw:403 Forbidden'
        Test-MPAIGOV1100 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'Agent 365' }
    }

    It 'skips with an error on any other failure' {
        Set-Catalog 'throw:400 Bad Request'
        Test-MPAIGOV1100 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}
