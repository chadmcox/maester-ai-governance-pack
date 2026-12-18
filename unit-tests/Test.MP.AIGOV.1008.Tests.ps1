# Dev-only Pester unit tests for Test-MPAIGOV1008. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovUnreadSummary.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1008.ps1"

    function New-Definition([hashtable]$Shape) {
        [pscustomobject]@{
            elementDetails = @(
                [pscustomobject]@{
                    elementType = 'AgentConnectors'
                    elements    = @([pscustomobject]@{ definition = ($Shape | ConvertTo-Json -Depth 10) })
                }
            )
        }
    }
    function New-Url([string]$Url) { New-Definition @{ toolSource = @{ remoteMcpServer = @{ mcpServerUrl = $Url } } } }

    $script:Mcp = [pscustomobject]@{ id = 'p1'; displayName = 'Vendor MCP'; elementTypes = @('MCPServers', 'AgentConnectors'); availableTo = 'allowedForAll'; isBlocked = $false }
    $script:Mcp2 = [pscustomobject]@{ id = 'p2'; displayName = 'Second MCP'; elementTypes = @('MCPServers', 'AgentConnectors'); availableTo = 'allowedForAll'; isBlocked = $false }
}

Describe 'Test-MPAIGOV1008' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes when every MCP server URL uses https' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp))
            , @('^copilot/admin/catalog/packages/p1$', (New-Url 'https://mcp.example.com/mcp'))
        )
        Test-MPAIGOV1008 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done' -and $Result -match '1 MCP server URL' }
    }

    It 'fails on a ws:// URL' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp))
            , @('^copilot/admin/catalog/packages/p1$', (New-Url 'ws://mcp.example.com/socket'))
        )
        Test-MPAIGOV1008 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'ws://mcp.example.com' }
    }

    It 'skips when MCP packages exist but no URL can be read from any definition (issue #93)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp))
            , @('^copilot/admin/catalog/packages/p1$', (New-Definition @{ toolSource = @{ remoteServer = @{ url = 'http://moved.example.com' } } }))
        )
        Test-MPAIGOV1008 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $Result -match 'no server definition could be read' }
    }

    It 'skips as a partial check when a package detail read fails and nothing was found' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp, $script:Mcp2))
            , @('^copilot/admin/catalog/packages/p1$', (New-Url 'https://mcp.example.com/mcp'))
            , @('^copilot/admin/catalog/packages/p2$', 'throw:503 Service Unavailable')
        )
        Test-MPAIGOV1008 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match '1 of 2' }
    }

    It 'counts a URL with no scheme as a parse failure instead of throwing' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp, $script:Mcp2))
            , @('^copilot/admin/catalog/packages/p1$', (New-Url 'mcp.example.com/no-scheme'))
            , @('^copilot/admin/catalog/packages/p2$', (New-Url 'http://plain.example.com/mcp'))
        )
        Test-MPAIGOV1008 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'http://plain.example.com' -and $Result -match '1 package\(s\) could not be evaluated' }
    }

    It 'passes when the only connector packages have no MCP server and none lists MCPServers' {
        $Connector = [pscustomobject]@{ id = 'p1'; displayName = 'API connector'; elementTypes = @('AgentConnectors'); availableTo = 'allowedForAll'; isBlocked = $false }
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($Connector))
            , @('^copilot/admin/catalog/packages/p1$', (New-Definition @{ toolSource = @{ openApi = @{ url = 'https://api.example.com' } } }))
        )
        Test-MPAIGOV1008 | Should -BeTrue
    }

    It 'fails High on a plain HTTP URL and names only the scheme and host' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp))
            , @('^copilot/admin/catalog/packages/p1$', (New-Url 'http://mcp.example.com/tenant/secret?key=1'))
        )
        Test-MPAIGOV1008 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'High' -and $Result -cmatch '^Found 1 MCP server endpoint' -and
            $Result -cmatch '\| p1 \| Vendor MCP \| http://mcp\.example\.com \|' -and $Result -cnotmatch 'secret'
        }
    }

    It 'skips when a package lists an MCP server but its definition has no URL (the shape may have changed)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($script:Mcp))
            , @('^copilot/admin/catalog/packages/p1$', (New-Definition @{ toolSource = @{ remoteMcpServer = @{ name = 'vendor' } } }))
        )
        Test-MPAIGOV1008 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^1 package\(s\) list an MCP server, but no MCP server URL could be read' -and
            $SkippedCustomReason -cnotmatch 'Not evaluated'
        }
    }
}
