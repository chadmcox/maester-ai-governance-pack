# Dev-only Pester unit tests for ConvertTo-AIGovMarkdownTable (issue #60). Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
}

Describe 'ConvertTo-AIGovMarkdownTable' {
    It 'writes a header, a separator and one escaped row per object, in property order' {
        $Rows = @(
            [pscustomobject]@{ Name = 'A | B'; Count = 2 }
            [pscustomobject]@{ Name = '<b>'; Count = 0 }
        )
        $Rows | ConvertTo-AIGovMarkdownTable -Property 'Name', 'Count' |
            Should -BeExactly "| Name | Count |`n| --- | --- |`n| A &#124; B | 2 |`n| &lt;b&gt; | 0 |"
    }

    It 'skips null items and leaves a missing property empty' {
        @($null, [pscustomobject]@{ Name = 'x' }) | ConvertTo-AIGovMarkdownTable -Property 'Name', 'Missing' |
            Should -BeExactly "| Name | Missing |`n| --- | --- |`n| x |  |"
    }

    It 'returns only the header for no input' {
        @() | ConvertTo-AIGovMarkdownTable -Property 'Name' | Should -BeExactly "| Name |`n| --- |"
    }

    It 'takes an array passed with -InputObject' {
        ConvertTo-AIGovMarkdownTable -InputObject @([pscustomobject]@{ N = 1 }, [pscustomobject]@{ N = 2 }) -Property 'N' |
            Should -BeExactly "| N |`n| --- |`n| 1 |`n| 2 |"
    }
}
