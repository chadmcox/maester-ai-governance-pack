# Dev-only Pester unit tests for Test-MPAIGOV1011 annotation defaults (issue #49). Not part of the
# installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    foreach ($Name in 'Get-AIGovCatalogPackage', 'Get-AIGovPackageCatalogSkipMessage', 'Test-AIGovPackageUserAccessible', 'Get-AIGovUnreadSummary') {
        . "$PSScriptRoot/../pack/helpers/$Name.ps1"
    }
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1011.ps1"

    function Set-ToolRoute([string]$Annotations) {
        $Tool = if ($Annotations) { "{`"name`":`"t`",`"annotations`":$Annotations}" } else { '{"name":"t"}' }
        $Definition = "{`"toolSource`":{`"remoteMcpServer`":{`"mcpServerUrl`":`"https://mcp.contoso.com`",`"mcpToolDescription`":{`"tools`":[$Tool]}}}}"
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Mcp'; elementTypes = @('MCPServers'); availableTo = 'allowedForAll' }))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentConnectors'; elements = @([pscustomobject]@{ definition = $Definition }) }) })
        )
    }
}

Describe 'Test-MPAIGOV1011 tool annotations' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes a tool with <Annotations>' -ForEach @(
        @{ Annotations = '{"readOnlyHint":true}' }
        @{ Annotations = '{"destructiveHint":false,"openWorldHint":false}' }
        @{ Annotations = '{"readOnlyHint":false,"destructiveHint":false,"openWorldHint":false}' }
    ) {
        Set-ToolRoute $Annotations
        Test-MPAIGOV1011 | Should -BeTrue
    }

    It 'fails a tool with <Name>' -ForEach @(
        @{ Name = 'no annotations'; Annotations = ''; RowPattern = 'destructiveHint \(not set\), openWorldHint \(not set\)' }
        @{ Name = 'empty annotations'; Annotations = '{}'; RowPattern = 'destructiveHint \(not set\), openWorldHint \(not set\)' }
        @{ Name = 'no destructiveHint'; Annotations = '{"openWorldHint":false}'; RowPattern = 'destructiveHint \(not set\) \|' }
        @{ Name = 'no openWorldHint'; Annotations = '{"destructiveHint":false}'; RowPattern = '\| openWorldHint \(not set\)' }
        @{ Name = 'an explicit destructiveHint on a read-only tool'; Annotations = '{"readOnlyHint":true,"destructiveHint":true}'; RowPattern = '\| destructiveHint \|' }
        @{ Name = 'an explicit openWorldHint on a read-only tool'; Annotations = '{"readOnlyHint":true,"openWorldHint":true}'; RowPattern = '\| openWorldHint \|' }
    ) {
        Set-ToolRoute $Annotations
        Test-MPAIGOV1011 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'Found 1 MCP tool' -and $Result -match $RowPattern }
    }

    It 'skips when the package detail cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Mcp'; elementTypes = @('MCPServers'); availableTo = 'allowedForAll' }))
            , @('^copilot/admin/catalog/packages/p1$', 'throw:503 Service Unavailable')
        )
        Test-MPAIGOV1011 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -cmatch '^Could not evaluate any of the 1 tenant-wide package\(s\)' -and $Result -cmatch 'detail read failed: 1'
        }
    }
}
