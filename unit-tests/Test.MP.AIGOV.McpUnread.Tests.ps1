# Dev-only Pester unit tests for issue #112: MCP checks must not pass when no server definition or
# tool list could be read. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    foreach ($Name in 'Get-AIGovCatalogPackage', 'Get-AIGovPackageCatalogSkipMessage', 'Test-AIGovPackageUserAccessible',
        'Test-AIGovCustomPackage', 'Get-AIGovMcpTool', 'Get-AIGovMcpToolFingerprint', 'ConvertTo-AIGovMarkdownCell', 'ConvertTo-AIGovMarkdownTable') {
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
