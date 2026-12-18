BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovTenantPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1073.ps1"

    $script:Agent = @{ id = 'p1'; displayName = 'HR agent'; type = 'custom'; version = '1.0.0'; elementTypes = @('DeclarativeCopilots'); availableTo = 'allowedForSome'; deployedTo = 'acquiredForNone'; isBlocked = $false }
    $script:Tool = @{ id = 'p2'; displayName = 'Stock server'; type = 'shared'; version = '2.0'; elementTypes = @('AgentConnectors'); availableTo = 'allowedForAll'; deployedTo = 'acquiredForNone'; isBlocked = $false }
    $script:Vendor = @{ id = 'p3'; displayName = 'Vendor agent'; type = 'external'; elementTypes = @('DeclarativeCopilots'); availableTo = 'allowedForAll'; isBlocked = $false }
    $script:Approved = @(
        @{ PackageId = 'p1'; Version = '1.0.0'; ElementTypes = 'DeclarativeCopilots'; AvailableTo = 'allowedForSome'; DeployedTo = 'acquiredForNone' }
        @{ PackageId = 'p2'; Version = '2.0'; ElementTypes = @('AgentConnectors'); AvailableTo = 'allowedForAll'; DeployedTo = 'acquiredForNone' }
    )

    function Set-PackageRoute([object[]]$Agents, [object]$Tools) {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Tools, 'elementTypes')
            , @('^copilot/admin/catalog/packages$', $Agents)
        )
    }
}

Describe 'Test-MPAIGOV1073' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when packages match, including a tool-only package, and ignores vendor packages' {
        Set-PackageRoute -Agents @($Agent, $Vendor) -Tools @($Tool)
        Test-MPAIGOV1073 -Baseline $Approved | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. All 2 reachable tenant-built package(s) match the approved baseline.' }
    }

    It 'passes and notes a baseline package that is no longer reachable' {
        Set-PackageRoute -Agents @($Agent) -Tools @()
        Test-MPAIGOV1073 -Baseline $Approved | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 reachable' -and $Result -cmatch '1 baseline package\(s\) are no longer reachable or present\.$' }
    }

    It 'passes the declared Medium severity on drift' {
        Set-PackageRoute -Agents @($Agent) -Tools @($Tool)
        Test-MPAIGOV1073 -Baseline @($Approved[0]) | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' }
    }

    It 'still fails on drift when tool packages cannot be listed, and says so' {
        $Newer = $Agent.Clone()
        $Newer.version = '1.1.0'
        Set-PackageRoute -Agents @($Newer) -Tools 'throw:400 Bad Request'
        Test-MPAIGOV1073 -Baseline $Approved | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -cmatch 'HR agent \| p1 \| Changed \| Version from 1\.0\.0 to 1\.1\.0' -and $Result -cmatch "Packages that contain only tools couldn't be listed" -and $Result -cnotmatch 'no longer reachable'
        }
    }

    It 'skips with an error when the catalog fails for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1073 -Baseline $Approved | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'skips without a baseline and notes when tool packages cannot be listed' {
        Set-PackageRoute -Agents @($Agent) -Tools 'throw:400 Bad Request'
        Test-MPAIGOV1073 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No agent package baseline is set' -and $Result -cmatch "Packages that contain only tools couldn't be listed"
        }
    }

    It 'fails and names what changed and what is new' {
        $Wider = $Agent.Clone()
        $Wider.availableTo = 'allowedForAll'
        Set-PackageRoute -Agents @($Wider) -Tools @($Tool)
        Test-MPAIGOV1073 -Baseline @($Approved[0]) | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match "HR agent \| p1 \| Changed \| AvailableTo from allowedForSome to allowedForAll" -and
            $Result -match 'Stock server \| p2 \| New'
        }
    }

    It 'skips and prints current values without a baseline' {
        Set-PackageRoute -Agents @($Agent) -Tools @($Tool)
        Test-MPAIGOV1073 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No agent package baseline is set' -and $Result -match '"PackageId": "p1"' -and $Result -match '"PackageId": "p2"'
        }
    }

    It 'skips NotAuthorized when the catalog cannot be read' {
        Set-AIGovGraphRoute @(, @('.', 'throw:403 Forbidden'))
        Test-MPAIGOV1073 -Baseline $Approved | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read the Copilot package catalog \(403\)" }
    }

    It 'skips as partial, not pass, when tool packages cannot be listed' {
        Set-PackageRoute -Agents @($Agent) -Tools 'throw:400 Bad Request'
        Test-MPAIGOV1073 -Baseline $Approved | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: the 1 package\(s\) that could be read match the baseline' }
    }
}
