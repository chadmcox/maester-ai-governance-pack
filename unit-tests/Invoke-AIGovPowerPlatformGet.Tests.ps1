BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovPowerPlatformGet.ps1"

    # Az.Accounts may not be installed where these tests run, so Mock needs a command to replace.
    if (-not (Get-Command Get-AzAccessToken -ErrorAction SilentlyContinue)) { function Get-AzAccessToken { param($ResourceUrl) } }
}

Describe 'Invoke-AIGovPowerPlatformGet' {
    BeforeEach { Mock Get-AzAccessToken { [pscustomobject]@{ Token = 'tok' } } }

    It 'returns $null for 401' {
        Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 401 (Unauthorized).' }
        $null -eq (Invoke-AIGovPowerPlatformGet -Path 'x') | Should -Be $true
    }

    It 'returns an empty list, not $null, when the response has no body' {
        Mock Invoke-RestMethod { $null }
        $Items = Invoke-AIGovPowerPlatformGet -Path 'x'
        $null -eq $Items | Should -Be $false
        @($Items).Count | Should -Be 0
    }

    It 'returns a single object without a value list as one item' {
        Mock Invoke-RestMethod { [pscustomobject]@{ environmentId = 'e1' } }
        $Items = @(Invoke-AIGovPowerPlatformGet -Path 'x')
        $Items.Count | Should -Be 1
        $Items[0].environmentId | Should -BeExactly 'e1'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
    }

    It 'sends a SecureString token as a plain bearer token, and trims a leading slash from the path' {
        Mock Get-AzAccessToken { [pscustomobject]@{ Token = (ConvertTo-SecureString 'secure-tok' -AsPlainText -Force) } }
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @() } }
        $null = Invoke-AIGovPowerPlatformGet -Path '/licensing/billingPolicies?api-version=2024-10-01'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Headers.Authorization -ceq 'Bearer secure-tok' -and $Uri -ceq 'https://api.powerplatform.com/licensing/billingPolicies?api-version=2024-10-01'
        }
        Should -Invoke Get-AzAccessToken -Times 1 -Exactly -ParameterFilter { $ResourceUrl -eq 'https://api.powerplatform.com' }
    }
}
