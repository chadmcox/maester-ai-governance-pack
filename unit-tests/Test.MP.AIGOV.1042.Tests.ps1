BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1042.ps1"
    if (-not (Get-Command Get-MtTenantContext -ErrorAction SilentlyContinue)) { function Get-MtTenantContext { param($Service, $Environment) } }
}

Describe 'Test-MPAIGOV1042' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = 'Commercial' } }
    }
    It 'passes an unset policy in <Name>, where web search is off by default (issue #69)' -ForEach @{ Name = 'GCC' }, @{ Name = 'DoD' } {
        $script:Cloud = $Name
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = $script:Cloud } }
        Set-AIGovGraphRoute @(, @('allowwebsearch', @{ value = $null; policyId = $null }))
        Test-MPAIGOV1042 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $null -eq $Severity -and $Result -ceq "Well done. No tenant-level policy sets web search, and in $Name it is off by default."
        }
    }

    It 'skips with a custom reason for a group-scoped setting (issue #69)' {
        Set-AIGovGraphRoute @(, @('allowwebsearch', 'throw:422 groupScopedSettingNotSupported'))
        Test-MPAIGOV1042 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'group-level' -and
            $SkippedCustomReason -cmatch '^The web search setting is scoped to a group-level Copilot policy, which the policy settings API does not return\.'
        }
    }


    It 'passes when web search is off (1)' {
        Set-AIGovGraphRoute @(, @('allowwebsearch', @{ id = 'microsoft.copilot.allowwebsearch'; value = '1' }))
        Test-MPAIGOV1042 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. Web search is off for Microsoft 365 Copilot and Copilot Chat.' }
    }

    It 'passes with a note when web search is limited to Web mode (2)' {
        Set-AIGovGraphRoute @(, @('allowwebsearch', @{ value = '2' }))
        Test-MPAIGOV1042 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Web mode' }
    }

    It 'preserves the singleton policy value instead of letting the paged helper unwrap it' {
        Mock Invoke-MtGraphRequest {
            if ($DisablePaging) {
                return @{ id = 'microsoft.copilot.allowwebsearch'; value = '1'; policyId = 'policy-1' }
            }
            '1'
        }
        Test-MPAIGOV1042 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -ParameterFilter { $DisablePaging -and $DisableCache }
    }

    It 'fails Low when no tenant policy sets it' {
        Set-AIGovGraphRoute @(, @('allowwebsearch', @{ value = $null; policyId = $null }))
        Test-MPAIGOV1042 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'default applies' }
    }

    It 'skips NotAuthorized in an app-only run' {
        Set-AIGovGraphRoute @(, @('allowwebsearch', 'throw:403 Forbidden'))
        Test-MPAIGOV1042 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'delegated' }
    }

    It 'skips with a custom reason on tooManyGroupPolicies' {
        Set-AIGovGraphRoute @(, @('allowwebsearch', 'throw:502 Bad Gateway tooManyGroupPolicies'))
        Test-MPAIGOV1042 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and
            $SkippedCustomReason -cmatch '^The tenant has more group-level Copilot policies than the policy settings API supports\.'
        }
    }
}
