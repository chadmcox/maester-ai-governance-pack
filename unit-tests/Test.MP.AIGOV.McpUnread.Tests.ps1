# Dev-only Pester unit tests for issue #112: MCP checks must not pass when no server definition or
# tool list could be read. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    foreach ($Name in 'Get-AIGovCatalogPackage', 'Get-AIGovPackageCatalogSkipMessage', 'Test-AIGovPackageUserAccessible',
        'Test-AIGovCustomPackage', 'Get-AIGovMcpTool', 'Get-AIGovMcpToolFingerprint', 'ConvertTo-AIGovMarkdownCell', 'ConvertTo-AIGovMarkdownTable', 'Get-AIGovUnreadSummary') {
        . "$PSScriptRoot/../pack/helpers/$Name.ps1"
    }
    foreach ($Id in 1008, 1010, 1011, 1016, 1038, 1039) { . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.$Id.ps1" }

    function Set-McpRoute([string]$Definition) {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Mcp'; type = 'lob'; elementTypes = @('AgentConnectors'); availableTo = 'allowedForAll' }))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentConnectors'; elements = @([pscustomobject]@{ definition = $Definition }) }) })
        )
    }
}

Describe 'MCP checks with unread definitions' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It '<Fn> skips when the definition is <Name>' -ForEach @(
        @{ Fn = 'Test-MPAIGOV1008'; Name = 'empty'; Definition = '' }
        @{ Fn = 'Test-MPAIGOV1008'; Name = 'an unknown shape'; Definition = '{"something":1}' }
        @{ Fn = 'Test-MPAIGOV1010'; Name = 'an unknown shape'; Definition = '{"something":1}' }
        @{ Fn = 'Test-MPAIGOV1011'; Name = 'an unknown shape'; Definition = '{"something":1}' }
        @{ Fn = 'Test-MPAIGOV1011'; Name = 'missing its tool list'; Definition = '{"toolSource":{"remoteMcpServer":{"mcpServerUrl":"https://mcp.contoso.com"}}}' }
        @{ Fn = 'Test-MPAIGOV1016'; Name = 'an unknown shape'; Definition = '{"something":1}' }
        @{ Fn = 'Test-MPAIGOV1038'; Name = 'an unknown shape'; Definition = '{"something":1}' }
        @{ Fn = 'Test-MPAIGOV1039'; Name = 'empty'; Definition = '' }
    ) {
        Set-McpRoute $Definition
        & $Fn | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause }
    }

    It '<Fn> still passes for a connector that is not MCP' -ForEach @(
        @{ Fn = 'Test-MPAIGOV1008' }, @{ Fn = 'Test-MPAIGOV1010' }, @{ Fn = 'Test-MPAIGOV1011' }, @{ Fn = 'Test-MPAIGOV1039' }
    ) {
        Set-McpRoute '{"toolSource":{"openApi":{}}}'
        & $Fn | Should -BeTrue
    }
}

Describe 'MCP checks name why a package was not evaluated (issue #146)' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    BeforeAll {
        $script:Ok = '{"toolSource":{"remoteMcpServer":{"mcpServerUrl":"https://learn.microsoft.com/mcp","authorization":{"type":"OAuthPluginVault"},"mcpToolDescription":{"tools":[{"name":"t","annotations":{"readOnlyHint":true}}]}}}}'
        $script:Shapes = @{
            OpenApi = '{"toolSource":{"openApiConnector":{"authorization":{"type":"ConnectionVault","referenceId":"shared_x"}}}}'
            Dynamic = '{"toolSource":{"remoteMcpServer":{"mcpServerUrl":"https://learn.microsoft.com/mcp","authorization":{"type":"OAuthPluginVault"}}}}'
            Unknown = '{"something":1}'
            NoTools = '{"toolSource":{"remoteMcpServer":{"mcpServerUrl":"https://learn.microsoft.com/mcp","authorization":{"type":"OAuthPluginVault"},"mcpToolDescription":{"file":"t.json"}}}}'
        }

        # p1 is readable unless -Alone; p2 is the package under test.
        function Set-ReasonRoute([string]$Shape, [switch]$Alone) {
            $Packages = @('p1', 'p2' | ForEach-Object { [pscustomobject]@{ id = $_; displayName = $_; type = 'lob'; elementTypes = @('MCPServers'); availableTo = 'allowedForAll' } })
            if ($Alone) { $Packages = @($Packages[1]) }
            $New = { param($Definition) [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentConnectors'; elements = @([pscustomobject]@{ definition = $Definition }) }) } }
            $P2 = if ($Shape -eq 'Failed') { 'throw:503 Service Unavailable' } else { & $New $script:Shapes[$Shape] }
            Set-AIGovGraphRoute @(
                , @('^copilot/admin/catalog/packages$', $Packages)
                , @('^copilot/admin/catalog/packages/p1$', (& $New $script:Ok))
                , @('^copilot/admin/catalog/packages/p2$', $P2)
            )
        }
    }

    It '<Fn> skips as partial and names <Shape>' -ForEach @(
        foreach ($Fn in 'Test-MPAIGOV1008', 'Test-MPAIGOV1010', 'Test-MPAIGOV1011', 'Test-MPAIGOV1016') {
            @{ Fn = $Fn; Shape = 'Failed'; Text = 'detail read failed: 1' }
            @{ Fn = $Fn; Shape = 'OpenApi'; Text = 'openApiConnector tool source, not read by this check: 1' }
            @{ Fn = $Fn; Shape = 'Unknown'; Text = 'definition missing or unreadable: 1' }
        }
        @{ Fn = 'Test-MPAIGOV1011'; Shape = 'Dynamic'; Text = 'dynamic tool discovery, no packaged tool list: 1' }
        @{ Fn = 'Test-MPAIGOV1011'; Shape = 'NoTools'; Text = 'definition missing or unreadable: 1' }
    ) {
        Set-ReasonRoute $Shape
        $script:Text = $Text
        & $Fn | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match $script:Text }
    }

    It '<Fn> skips and names the reason when nothing could be evaluated' -ForEach @(
        @{ Fn = 'Test-MPAIGOV1008' }, @{ Fn = 'Test-MPAIGOV1010' }, @{ Fn = 'Test-MPAIGOV1011' }, @{ Fn = 'Test-MPAIGOV1016' }
    ) {
        Set-ReasonRoute 'OpenApi' -Alone
        & $Fn | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $Result -match 'openApiConnector tool source' }
    }

    It 'counts each reason separately' {
        Get-AIGovUnreadSummary -Reason 'OpenApiConnector', 'DetailReadFailed', 'OpenApiConnector' |
            Should -Be 'detail read failed: 1; openApiConnector tool source, not read by this check: 2'
    }
}
