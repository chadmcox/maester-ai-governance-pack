BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovUnreadSummary.ps1"
}

Describe 'Get-AIGovUnreadSummary' {
    It 'labels every known reason, in a fixed order, with its count' {
        Get-AIGovUnreadSummary -Reason 'DefinitionUnreadable', 'DynamicToolDiscovery', 'DefinitionUnreadable', 'OpenApiConnector', 'DetailReadFailed' |
            Should -BeExactly 'detail read failed: 1; dynamic tool discovery, no packaged tool list: 1; openApiConnector tool source, not read by this check: 1; definition missing or unreadable: 2'
    }

    It 'returns an empty string for no reasons or only unknown ones' {
        Get-AIGovUnreadSummary -Reason @() | Should -BeExactly ''
        Get-AIGovUnreadSummary -Reason 'SomethingElse' | Should -BeExactly ''
    }
}
