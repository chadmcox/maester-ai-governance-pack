# Dev-only Pester unit tests for the Test-MPAIGOV1010 default allowlist (issue #74). Not part of the
# installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    foreach ($Name in 'Get-AIGovCatalogPackage', 'Get-AIGovPackageCatalogSkipMessage', 'Test-AIGovPackageUserAccessible', 'Get-AIGovUnreadSummary') {
        . "$PSScriptRoot/../pack/helpers/$Name.ps1"
    }
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1010.ps1"

    function Set-UrlRoute([string]$Url) {
        $Definition = @{ toolSource = @{ remoteMcpServer = @{ mcpServerUrl = $Url } } } | ConvertTo-Json -Depth 10
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Mcp'; elementTypes = @('MCPServers'); availableTo = 'allowedForAll' }))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentConnectors'; elements = @([pscustomobject]@{ definition = $Definition }) }) })
        )
    }
}

Describe 'Test-MPAIGOV1010 allowlist' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'fails a server on shared customer hosting: <Url>' -ForEach @(
        @{ Url = 'https://x.azurewebsites.net/mcp' }
        @{ Url = 'https://x.blob.core.windows.net/mcp' }
        @{ Url = 'https://x.eastus.cloudapp.azure.com/mcp' }
        @{ Url = 'https://microsoft.com.example.net/mcp' }
    ) {
        Set-UrlRoute $Url
        Test-MPAIGOV1010 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '\| p1 \| Mcp \|' }
    }

    It 'passes a Microsoft-run host: <Url>' -ForEach @(
        @{ Url = 'https://learn.microsoft.com/api/mcp' }
        @{ Url = 'https://mcp.ai.azure.com' }
        @{ Url = 'https://mcp.dev.azure.com/contoso' }
    ) {
        Set-UrlRoute $Url
        Test-MPAIGOV1010 | Should -BeTrue
    }

    It 'skips NotAuthorized, not passes, when the catalog cannot be read' {
        Mock Invoke-MtGraphRequest { throw '403 Forbidden' }
        Test-MPAIGOV1010 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips, not passes, when a server definition cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Mcp'; elementTypes = @('MCPServers'); availableTo = 'allowedForAll' }))
            , @('^copilot/admin/catalog/packages/p1$', 'throw:429 Too Many Requests')
        )
        Test-MPAIGOV1010 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -cmatch '^Could not evaluate any of the 1 package\(s\)' -and $Result -cmatch 'detail read failed: 1'
        }
    }

    It 'passes a host the tenant allows' {
        Set-UrlRoute 'https://x.azurewebsites.net/mcp'
        Test-MPAIGOV1010 -AllowedHosts 'x.azurewebsites.net' | Should -BeTrue
    }

    It 'keeps the manifest default in step with the function default' {
        $Manifest = Get-Content "$PSScriptRoot/../pack/maester-pack.json" -Raw | ConvertFrom-Json
        $Setting = $Manifest.Settings.'AIGOV.AllowedMcpHosts'
        foreach ($Id in 1010, 1053) {
            $Source = Get-Content "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.$Id.ps1" -Raw
            $Block = [regex]::Match($Source, '(?s)\[string\[\]\]\$AllowedHosts = @\((.*?)\)').Groups[1].Value
            $Code = @([regex]::Matches($Block, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
            Compare-Object ($Code | Sort-Object) (@($Setting.Default) | Sort-Object) | Should -BeNullOrEmpty
        }
    }
}
