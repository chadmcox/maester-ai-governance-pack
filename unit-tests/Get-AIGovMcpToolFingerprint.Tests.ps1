# Dev-only Pester unit tests for Get-AIGovMcpToolFingerprint (issue #60). More cases are in
# Test.MP.AIGOV.1038-1039.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovMcpToolFingerprint.ps1"

    function Get-Print([hashtable]$Change = @{}) {
        $Tool = @{
            ToolName = 'search'; Description = 'Searches.'; ServerUrl = 'https://mcp.vendor.example/mcp'; AuthType = 'None'
            InputSchema = [pscustomobject]@{ type = 'object' }; Annotations = [pscustomobject]@{ readOnlyHint = $true }
        }
        foreach ($Key in $Change.Keys) { $Tool[$Key] = $Change[$Key] }
        $Tool | Get-AIGovMcpToolFingerprint
    }
}

Describe 'Get-AIGovMcpToolFingerprint' {
    It 'changes when the <Field> changes' -ForEach @(
        @{ Field = 'tool name'; Change = @{ ToolName = 'Search' } }
        @{ Field = 'input schema'; Change = @{ InputSchema = [pscustomobject]@{ type = 'object'; required = @('q') } } }
        @{ Field = 'annotations'; Change = @{ Annotations = [pscustomobject]@{ readOnlyHint = $false } } }
        @{ Field = 'annotations, when they are removed'; Change = @{ Annotations = $null } }
    ) {
        Get-Print $Change | Should -Not -Be (Get-Print)
    }

    It 'uses a server value that is not an absolute URL as it is' {
        Get-Print @{ ServerUrl = 'vendor server' } | Should -Not -Be (Get-Print @{ ServerUrl = 'Vendor Server' })
        Get-Print @{ ServerUrl = 'vendor server' } | Should -Be (Get-Print @{ ServerUrl = 'vendor server' })
    }
}
