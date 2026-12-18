# Dev-only Pester unit tests for ConvertTo-AIGovMarkdownCell (issue #60). More cases are in
# Test.MP.AIGOV.Helpers.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
}

Describe 'ConvertTo-AIGovMarkdownCell' {
    It 'escapes a backslash before a pipe, so the pipe stays encoded' {
        ConvertTo-AIGovMarkdownCell -Text 'a\|b' | Should -BeExactly 'a\\&#124;b'
    }

    It 'leaves plain text, including underscores and URLs, as it is' {
        ConvertTo-AIGovMarkdownCell -Text 'mcp_server https://mcp.example.com/a_b' | Should -BeExactly 'mcp_server https://mcp.example.com/a_b'
    }

    It 'collapses a lone carriage return like other line breaks' {
        ConvertTo-AIGovMarkdownCell -Text "first`rsecond" | Should -BeExactly 'first second'
    }
}
