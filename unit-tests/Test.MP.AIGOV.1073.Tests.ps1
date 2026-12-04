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
            $SkippedBecause -eq 'Custom' -and $Result -match '"PackageId": "p1"' -and $Result -match '"PackageId": "p2"'
        }
    }

    It 'skips NotAuthorized when the catalog cannot be read' {
        Set-AIGovGraphRoute @(, @('.', 'throw:403 Forbidden'))
        Test-MPAIGOV1073 -Baseline $Approved | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips as partial, not pass, when tool packages cannot be listed' {
        Set-PackageRoute -Agents @($Agent) -Tools 'throw:400 Bad Request'
        Test-MPAIGOV1073 -Baseline $Approved | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match '^Partial check' }
    }
}
