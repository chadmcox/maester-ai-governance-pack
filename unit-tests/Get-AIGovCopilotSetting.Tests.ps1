# Dev-only Pester unit tests for Get-AIGovCopilotSetting (issue #60). More cases are in
# Test.MP.AIGOV.1061-1067.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotSetting.ps1"
    # Az.Accounts may not be installed where these tests run, so Mock needs a command to replace.
    if (-not (Get-Command Get-AzAccessToken -ErrorAction SilentlyContinue)) { function Get-AzAccessToken { [CmdletBinding()] param([string]$ResourceUrl) } }
}

Describe 'Get-AIGovCopilotSetting' {
    BeforeEach {
        Mock Get-AzAccessToken { [pscustomobject]@{ Token = (ConvertTo-SecureString 'tok' -AsPlainText -Force) } }
    }

    It 'asks for a Power Platform API token and sends a secure-string token as plain bearer text' {
        Mock Invoke-RestMethod { @{ results = @(@{ settingName = 'A' }) } }
        $null = Get-AIGovCopilotSetting -EnvironmentId 'e1'
        Should -Invoke Get-AzAccessToken -Times 1 -Exactly -ParameterFilter { $ResourceUrl -ceq 'https://api.powerplatform.com' }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Headers.Authorization -ceq 'Bearer tok' -and $Method -eq 'Get' }
    }

    It 'returns $null for a 401' {
        Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 401 (Unauthorized).' }
        $null -eq (Get-AIGovCopilotSetting -EnvironmentId 'e1') | Should -BeTrue
    }

    It 'returns an empty list, not $null, when the environment has no settings, and drops null rows' {
        Mock Invoke-RestMethod { @{ results = @() } }
        $Settings = Get-AIGovCopilotSetting -EnvironmentId 'e1'
        , $Settings | Should -BeOfType [object[]]
        $Settings.Count | Should -Be 0

        Mock Invoke-RestMethod { @{ results = @($null, @{ settingName = 'A' }) } }
        (Get-AIGovCopilotSetting -EnvironmentId 'e1').Count | Should -Be 1
    }

    It 'does not treat a 4040 in an error message as a 404' {
        Mock Invoke-RestMethod { throw 'Request failed with code 4040' }
        { Get-AIGovCopilotSetting -EnvironmentId 'e1' } | Should -Throw -ExpectedMessage '*4040*'
    }

    It 'leaves a token failure to the caller' {
        Mock Get-AzAccessToken { throw 'Run Connect-AzAccount to login.' }
        Mock Invoke-RestMethod { @{ results = @() } }
        { Get-AIGovCopilotSetting -EnvironmentId 'e1' } | Should -Throw -ExpectedMessage '*Connect-AzAccount*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
}
