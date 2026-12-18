# Dev-only Pester unit tests for Get-AIGovMcpTool (issue #60). Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovMcpTool.ps1"

    function New-Detail([string[]]$Definitions) {
        [pscustomobject]@{
            elementDetails = @(
                [pscustomobject]@{ elementType = 'AgentConnectors'; elements = @($Definitions | ForEach-Object { [pscustomobject]@{ definition = $_ } }) }
            )
        }
    }
    function New-Server([object]$Tools, [string]$Auth = 'OAuthPluginVault') {
        $Server = @{ mcpServerUrl = 'https://mcp.vendor.example/mcp'; authorization = @{ type = $Auth } }
        if ($null -ne $Tools) { $Server.mcpToolDescription = @{ tools = $Tools } }
        @{ toolSource = @{ remoteMcpServer = $Server } } | ConvertTo-Json -Depth 20
    }
    $script:Mcp = [pscustomobject]@{ id = 'p1'; displayName = 'Vendor MCP'; elementTypes = @('MCPServers', 'AgentConnectors') }
    $script:Connector = [pscustomobject]@{ id = 'p1'; displayName = 'API connector'; elementTypes = @('AgentConnectors') }
}

Describe 'Get-AIGovMcpTool' {
    It 'returns one row per tool with the server, authentication and definition, and drops null tools' {
        $Tool = @{ name = 'search'; description = 'Searches.'; inputSchema = @{ type = 'object' }; annotations = @{ readOnlyHint = $true } }
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages/p1$', (New-Detail @(New-Server @($Tool, $null)))))
        $Rows = @($script:Mcp | Get-AIGovMcpTool)
        $Rows.Count | Should -Be 1
        $Rows[0].PackageId | Should -BeExactly 'p1'
        $Rows[0].PackageName | Should -BeExactly 'Vendor MCP'
        $Rows[0].ServerUrl | Should -BeExactly 'https://mcp.vendor.example/mcp'
        $Rows[0].AuthType | Should -BeExactly 'OAuthPluginVault'
        $Rows[0].ToolName | Should -BeExactly 'search'
        $Rows[0].Description | Should -BeExactly 'Searches.'
        $Rows[0].InputSchema.type | Should -BeExactly 'object'
        $Rows[0].Annotations.readOnlyHint | Should -BeTrue
        $Rows[0].Failed | Should -BeFalse
    }

    It 'returns a failed row with no reason when the detail read fails' {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages/p1$', 'throw:503 Service unavailable'))
        $Rows = @($script:Mcp | Get-AIGovMcpTool)
        $Rows.Count | Should -Be 1
        $Rows[0].Failed | Should -BeTrue
        $Rows[0].PSObject.Properties.Name | Should -Not -Contain 'FailureReason'
    }

    It 'returns a failed row when a definition is not JSON, and still reads the other definitions' {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages/p1$', (New-Detail @('{not json', (New-Server @(@{ name = 'ok' }))))))
        $Rows = @($script:Mcp | Get-AIGovMcpTool)
        $Rows.Count | Should -Be 2
        @($Rows | Where-Object Failed).Count | Should -Be 1
        @($Rows | Where-Object { -not $_.Failed }).ToolName | Should -Be @('ok')
    }

    It 'marks a server that lists no tool definitions as ToolDefinitionsUnavailable' {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages/p1$', (New-Detail @(New-Server $null))))
        $Rows = @($script:Mcp | Get-AIGovMcpTool)
        $Rows.Count | Should -Be 1
        $Rows[0].Failed | Should -BeTrue
        $Rows[0].FailureReason | Should -BeExactly 'ToolDefinitionsUnavailable'
    }

    It 'returns nothing for a non-MCP connector in a package that does not declare an MCP server' {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages/p1$', (New-Detail @('{"toolSource":{"openApiConnector":{"id":"x"}}}'))))
        @($script:Connector | Get-AIGovMcpTool).Count | Should -Be 0
    }

    It 'marks a package as DefinitionUnreadable when <Case>' -ForEach @(
        @{ Case = 'a declared MCP server has another tool source'; Definitions = @('{"toolSource":{"openApiConnector":{"id":"x"}}}') }
        @{ Case = 'the definition has no tool source'; Definitions = @('{"name":"x"}') }
        @{ Case = 'every definition is empty'; Definitions = @('', ' ') }
    ) {
        Set-AIGovGraphRoute @(, @('^copilot/admin/catalog/packages/p1$', (New-Detail $Definitions)))
        $Rows = @($script:Mcp | Get-AIGovMcpTool)
        $Rows.Count | Should -Be 1
        $Rows[0].Failed | Should -BeTrue
        $Rows[0].FailureReason | Should -BeExactly 'DefinitionUnreadable'
    }

    It 'skips a package with no id without reading it' {
        Mock Invoke-MtGraphRequest {}
        @([pscustomobject]@{ id = ' '; displayName = 'Blank' } | Get-AIGovMcpTool).Count | Should -Be 0
        Should -Invoke Invoke-MtGraphRequest -Times 0 -Exactly
    }
}
