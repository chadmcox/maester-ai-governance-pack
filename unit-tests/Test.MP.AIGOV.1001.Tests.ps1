# Dev-only Pester unit tests for Test-MPAIGOV1001. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1001.ps1"

    function Set-AdoptionRoute([string[]]$Elements, [int]$ActiveUsers = 0) {
        $Rows = @(1..20 | ForEach-Object { [pscustomobject]@{ copilotAgentLastActivityDate = if ($_ -le $ActiveUsers) { '2026-12-01' } else { '' } } })
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; elementTypes = $Elements }))
            , @('getMicrosoft365CopilotUsageUserDetail', $Rows)
        )
    }
}

Describe 'Test-MPAIGOV1001' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes at or above the threshold for the element type <_> seen live' -ForEach @('Bots', 'DeclarativeCopilots', 'CustomEngineCopilots') {
        Set-AdoptionRoute -Elements @($_) -ActiveUsers 2
        Test-MPAIGOV1001 | Should -BeTrue
    }

    It 'fails below the threshold' {
        Set-AdoptionRoute -Elements @('DeclarativeCopilots') -ActiveUsers 0
        Test-MPAIGOV1001 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match '0 of 20' }
    }

    It 'skips when the catalog has only tools and apps' {
        Set-AdoptionRoute -Elements @('AgentConnectors', 'MCPServers')
        Test-MPAIGOV1001 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'reports no agents' }
    }
}
