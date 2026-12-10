BeforeAll {
    function Get-AzAccessToken { [CmdletBinding()] param([string]$ResourceUrl) }
    function Get-AzContext {}
    function Invoke-AzRestMethod { [CmdletBinding()] param([string]$Method, [string]$Path, [string]$Payload) }
    $script:Tool = "$PSScriptRoot/../tools/Get-CopilotGovernanceSetting.ps1"
}

Describe 'Get-CopilotGovernanceSetting' {
    BeforeEach {
        $script:OutputPath = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $null = New-Item -ItemType Directory -Path $OutputPath
        Mock Get-AzAccessToken { @{ Token = (ConvertTo-SecureString 'test-token' -AsPlainText -Force) } }
        Mock Get-AzContext { @{ Tenant = @{ Id = 'tenant' } } }
        Mock Invoke-AzRestMethod {
            $Body = $Payload | ConvertFrom-Json
            $Data = if ($Body.options.'$skipToken' -eq 'page2') {
                @{ data = @(@{ environmentId = 'two' }); resultTruncated = 'false' }
            } else {
                @{ data = @(@{ environmentId = 'one' }); '$skipToken' = 'page2'; resultTruncated = 'false' }
            }
            @{ StatusCode = 200; Content = ($Data | ConvertTo-Json -Depth 5) }
        }
        Mock Invoke-RestMethod {
            if ($Method -eq 'Post') { return @{ results = @(@{ settingName = 'Summary'; platformProduct = 'CopilotStudio' }) } }
            $EnvironmentId = if ($Uri -match '/environments/([^/]+)/') { $Matches[1] }
            @{ results = @(
                @{ environmentId = $EnvironmentId; settingName = 'CopilotStudio_CUAEnabled'; platformProduct = 'CopilotStudio'; value = $false }
                @{ environmentId = $EnvironmentId; settingName = 'Other'; platformProduct = 'PowerApps'; value = $true }
            ) }
        }
    }

    It 'exports every environment page, filters products, and leaves false values intact' {
        & $Tool -OutputPath $OutputPath -PlatformProduct CopilotStudio | Out-Null
        $Rows = @(Import-Csv (Get-ChildItem $OutputPath -Filter '*environments*.csv').FullName)
        $Rows.environmentId | Should -Be @('one', 'two')
        $Rows.value | Should -Be @('False', 'False')
        $Json = Get-Content (Get-ChildItem $OutputPath -Filter '*.json').FullName -Raw | ConvertFrom-Json
        @($Json.environments).Count | Should -Be 2
        @($Json.summary).Count | Should -Be 1
        Should -Invoke Invoke-AzRestMethod -Times 2 -Exactly
    }

    It 'warns about an unread environment instead of exporting it as a clean result' {
        Mock Invoke-RestMethod { throw '403 Forbidden' } -ParameterFilter { $Uri -match '/environments/two/' }
        Mock Write-Warning {}
        & $Tool -OutputPath $OutputPath | Out-Null
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -match 'two.*403' }
        $Rows = @(Import-Csv (Get-ChildItem $OutputPath -Filter '*environments*.csv').FullName)
        @($Rows | Where-Object environmentId -EQ 'two').Count | Should -Be 0
    }

    It 'stops before writing exports on an HTTP error from Resource Graph' {
        Mock Invoke-AzRestMethod { @{ StatusCode = 403; Content = '{"error":{"code":"Forbidden"}}' } }
        { & $Tool -OutputPath $OutputPath } | Should -Throw '*HTTP 403*'
        Get-ChildItem $OutputPath -Filter 'copilot-settings-*' | Should -BeNullOrEmpty
    }

    It 'stops before writing exports on an unpageable truncated inventory' {
        Mock Invoke-AzRestMethod { @{ StatusCode = 200; Content = '{"data":[{"environmentId":"one"}],"resultTruncated":"true"}' } }
        { & $Tool -OutputPath $OutputPath } | Should -Throw '*truncated*'
        Get-ChildItem $OutputPath -Filter 'copilot-settings-*' | Should -BeNullOrEmpty
    }

    It 'stops on repeated continuation tokens' {
        Mock Invoke-AzRestMethod { @{ StatusCode = 200; Content = '{"data":[],"$skipToken":"same","resultTruncated":"false"}' } }
        { & $Tool -OutputPath $OutputPath } | Should -Throw '*repeated*'
    }
}
