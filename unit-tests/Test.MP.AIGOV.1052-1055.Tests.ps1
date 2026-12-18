BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1052.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1053.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1054.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1055.ps1"

    function New-Risk([string]$Agent, [string]$Platform, [string]$Title, [string]$Severity, [bool]$HasOwners = $true) {
        [pscustomobject]@{ AgentId = [guid]::NewGuid().Guid; AgentName = $Agent; Platform = $Platform; PublishedStatus = 'Published'; HasOwners = $HasOwners; HasSourceId = $false; Title = $Title; Severity = $Severity }
    }
    function New-Mcp([string]$Agent, [string]$Published, [string]$Endpoint, [string]$Approval = '') {
        [pscustomobject]@{ AgentId = [guid]::NewGuid().Guid; AgentName = $Agent; Platform = 'Copilot Studio'; PublishedStatus = $Published; McpName = 'server'; McpType = 'http'; Endpoint = $Endpoint; Approval = $Approval }
    }
    function New-LocalMcp([string]$Agent, [string]$Name, [string]$Command) {
        [pscustomobject]@{ AgentId = [guid]::NewGuid().Guid; AgentName = $Agent; Platform = 'LocalAgents'; PublishedStatus = ''; Origin = 'Local'; McpName = $Name; McpType = 'stdio'; Endpoint = $Command; Approval = '' }
    }
}

Describe 'Test-MPAIGOV1052' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'passes when no indicator reaches the minimum severity' {
        Mock Invoke-MtGraphSecurityQuery { @((New-Risk 'Bot' 'Copilot Studio' 'Published Agent' 'Low')) }
        Test-MPAIGOV1052 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '1 lower-severity' }
    }

    It 'fails Medium for High and Medium indicators, including local agents' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-Risk 'Claude Desktop' 'LocalAgents' 'Running on a Device with Vulnerabilities' 'High'),
                (New-Risk 'Old bot' 'Copilot Studio' 'Dormant agent' 'Medium'),
                (New-Risk 'Bot' 'Copilot Studio' 'Published Agent' 'Low')
            ) }
        Test-MPAIGOV1052 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 agent' -and $Result -match 'Running on a Device with Vulnerabilities' -and $Result -match '1 lower-severity'
        }
    }

    It 'honors AIGOV.MinAgentRiskSeverity' {
        Mock Invoke-MtGraphSecurityQuery { @((New-Risk 'Old bot' 'Copilot Studio' 'Dormant agent' 'Medium')) }
        Test-MPAIGOV1052 -MinSeverity High | Should -Be $true
    }

    It 'leaves out catalog vendor agents and excluded platforms' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-Risk 'Store agent' 'Other' 'Dormant agent' 'High' $false),
                (New-Risk 'Foundry bot' 'Foundry' 'Dormant agent' 'High')
            ) }
        Test-MPAIGOV1052 -ExcludedPlatforms 'Foundry' | Should -Be $true
    }

    It 'skips when AgentsInfo is missing' {
        Mock Invoke-MtGraphSecurityQuery { throw "Failed to resolve table expression named 'AgentsInfo'" }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^The AgentsInfo advanced hunting table isn't available" -and $SkippedCustomReason -cmatch 'Agent 365' }
    }

    It 'skips as not authorized on a 403' {
        Mock Invoke-MtGraphSecurityQuery { throw 'Response status code does not indicate success: Forbidden (403)' }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'ThreatHunting\.Read\.All' }
    }

    It 'skips with Error when the risk query fails, without running the probe' {
        Mock Invoke-MtGraphSecurityQuery { throw 'Query timed out' }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
        Should -Invoke Invoke-MtGraphSecurityQuery -Times 1 -Exactly
    }

    It 'skips when the risk data probe returns no row' {
        Mock Invoke-MtGraphSecurityQuery { @() }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't confirm that AgentsInfo has risk indicator data" }
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $Result -match 'Well done' }
    }

    It 'skips when no agent has risk indicator data, instead of saying Well done (issue #79)' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'AgentsWithRiskData' } { @([pscustomobject]@{ Agents = 12; AgentsWithRiskData = 0 }) }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'AgentsWithRiskData' } { @() }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'None of the 12 agent' -and $SkippedCustomReason -match 'E7'
        }
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $Result -match 'Well done' }
    }

    It 'passes when agents have risk data but no active exposure indicator' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'AgentsWithRiskData' } { @([pscustomobject]@{ Agents = 12; AgentsWithRiskData = 9 }) }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'AgentsWithRiskData' } { @() }
        Test-MPAIGOV1052 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done' -and $Result -match '9 of 12 agent' }
    }

    It 'skips when Defender lists no agents (issue #129)' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'AgentsWithRiskData' } { @([pscustomobject]@{ Agents = 0; AgentsWithRiskData = 0 }) }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'AgentsWithRiskData' } { @() }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'no active agent' }
    }

    It 'skips with Error when the risk data probe fails' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'AgentsWithRiskData' } { throw 'Query timed out' }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'AgentsWithRiskData' } { @() }
        Test-MPAIGOV1052 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
        Should -Invoke Invoke-MtGraphSecurityQuery -Times 1 -Exactly -ParameterFilter { $Query -match 'AgentsWithRiskData' }
    }
}

Describe 'Test-MPAIGOV1053' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'skips as partial for an endpoint without a scheme (issue #69)' {
        Mock Invoke-MtGraphSecurityQuery { @((New-Mcp 'A' 'Draft' 'mcp.vendor.example/mcp')) }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'no URL scheme' }
    }


    It 'passes for HTTPS Microsoft hosts, including cloud.microsoft' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-Mcp 'CLI' '' 'https://learn.microsoft.com/api/mcp'),
                (New-Mcp 'CLI' '' 'https://mcp.svc.cloud.microsoft/enterprise'),
                (New-Mcp 'Entra' 'Draft' '' 'always_allow')
            ) }
        Test-MPAIGOV1053 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 3 MCP server\(s\) Defender found' }
    }

    It 'skips as not authorized on a 403' {
        Mock Invoke-MtGraphSecurityQuery { throw 'Response status code does not indicate success: Forbidden (403)' }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'ThreatHunting\.Read\.All' }
    }

    It 'skips when AgentsInfo is missing' {
        Mock Invoke-MtGraphSecurityQuery { throw "Failed to resolve table expression named 'AgentsInfo'" }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^The AgentsInfo advanced hunting table isn't available" }
    }

    It 'skips with Error when the MCP query fails, without running the probe' {
        Mock Invoke-MtGraphSecurityQuery { throw 'Query timed out' }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
        Should -Invoke Invoke-MtGraphSecurityQuery -Times 1 -Exactly
    }

    It 'fails for plain HTTP, unlisted hosts and always_allow on a published agent, showing scheme and host only' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-Mcp 'A' '' 'http://mcp.example.com/path?key=secret'),
                (New-Mcp 'B' 'Published' '' 'always_allow')
            ) }
        Test-MPAIGOV1053 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 of 2' -and $Result -match 'plain HTTP; host not on the allowlist' -and
            $Result -match 'runs tools without asking' -and $Result -match 'http://mcp.example.com' -and $Result -notmatch 'secret'
        }
    }

    It 'fails on a shared-hosting host and honors AIGOV.AllowedMcpHosts (issue #74)' {
        Mock Invoke-MtGraphSecurityQuery { @((New-Mcp 'A' 'Draft' 'https://x.azurewebsites.net/mcp')) }
        Test-MPAIGOV1053 | Should -Be $false
        Test-MPAIGOV1053 -AllowedHosts 'x.azurewebsites.net' | Should -Be $true
    }

    It 'skips as partial when a published agent server has no approvalModeKind (issue #74)' {
        Mock Invoke-MtGraphSecurityQuery { @((New-Mcp 'A' 'Published' 'https://learn.microsoft.com/api/mcp')) }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '1 MCP server\(s\) on published agents have no approvalModeKind' }
    }

    It 'still fails, and counts the servers with no approvalModeKind (issue #74)' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-Mcp 'A' 'Published' 'http://learn.microsoft.com/api/mcp'),
                (New-Mcp 'B' 'Published' 'https://learn.microsoft.com/api/mcp' 'some_other_mode')
            ) }
        Test-MPAIGOV1053 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 of 2' -and $Result -match '1 MCP server\(s\) on published agents have no approvalModeKind' }
    }

    It 'passes when agents exist but Defender reports no MCP servers' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'WithColumn' } { @([pscustomobject]@{ Agents = 4; LocalAgents = 1; WithColumn = 4 }) }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'WithColumn' } { @() }
        Test-MPAIGOV1053 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '4 agent\(s\), 1 of them local' }
    }

    It 'skips when <Name> (issue #129)' -ForEach @(
        @{ Name = 'AgentsInfo has no agent'; Agents = 0; WithColumn = 0; Reason = 'no agent record' }
        @{ Name = 'the McpServers column is absent'; Agents = 4; WithColumn = 0; Reason = 'no McpServers column' }
    ) {
        $script:Probe = [pscustomobject]@{ Agents = $Agents; LocalAgents = 0; WithColumn = $WithColumn }
        $script:Reason = $Reason
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'WithColumn' } { $script:Probe }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'WithColumn' } { @() }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match $script:Reason }
    }

    It 'reads local MCP servers from RawAgentInfo in the same query (issue #66)' {
        Mock Invoke-MtGraphSecurityQuery { @() } -ParameterFilter { $Query -notmatch 'WithColumn' }
        Mock Invoke-MtGraphSecurityQuery { [pscustomobject]@{ Agents = 1; LocalAgents = 1; WithColumn = 1 } } -ParameterFilter { $Query -match 'WithColumn' }
        Test-MPAIGOV1053 | Should -Be $true
        Should -Invoke Invoke-MtGraphSecurityQuery -Times 1 -ParameterFilter {
            $Query -match 'localAgentMetadata\.localMcps' -and $Query -match 'Origin = "Local"' -and $Query -match 'union Local'
        }
    }

    It 'fails Medium for a local MCP server not on the approved list, showing only the program name (issue #66)' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-LocalMcp 'Claude Code' 'filesystem' 'C:\Tools\node.exe server.js --token=secret'),
                (New-Mcp 'CLI' '' 'https://learn.microsoft.com/api/mcp')
            ) }
        Test-MPAIGOV1053 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 1 of 2' -and $Result -match 'local MCP server not on the approved list' -and
            $Result -match '\(local\) node\.exe' -and $Result -notmatch 'secret' -and $Result -notmatch 'server\.js' -and
            $Result -match 'AIGOV.ApprovedLocalMcpServers' -and $Result -notmatch 'no URL scheme'
        }
    }

    It 'keeps a quoted program path with spaces whole and shows only its file name (issue #66)' {
        Mock Invoke-MtGraphSecurityQuery { @((New-LocalMcp 'Copilot CLI' 'git' '"C:\Program Files\nodejs\npx.cmd" -y @scope/server-git')) }
        Test-MPAIGOV1053 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '\(local\) npx\.cmd' -and $Result -notmatch 'server-git' }
    }

    It 'passes a local MCP server approved by name or by command, with wildcards (issue #66)' {
        Mock Invoke-MtGraphSecurityQuery { @(
                (New-LocalMcp 'Claude Code' 'filesystem' 'npx -y @modelcontextprotocol/server-filesystem'),
                (New-LocalMcp 'Copilot CLI' 'github' 'docker run ghcr.io/github/github-mcp-server')
            ) }
        Test-MPAIGOV1053 | Should -Be $false
        Test-MPAIGOV1053 -ApprovedLocalMcpServers 'filesystem', '*github-mcp-server*' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done' }
    }

    It 'does not apply the HTTPS, host or approval rules to a local MCP server (issue #66)' {
        Mock Invoke-MtGraphSecurityQuery { @((New-LocalMcp 'Claude Code' 'helper' 'python helper.py')) }
        Test-MPAIGOV1053 -ApprovedLocalMcpServers 'helper' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }

    It 'skips with Error when the MCP probe fails (issue #129)' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'WithColumn' } { throw 'Query timed out' }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'WithColumn' } { @() }
        Test-MPAIGOV1053 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
        Should -Invoke Invoke-MtGraphSecurityQuery -Times 1 -Exactly -ParameterFilter { $Query -match 'WithColumn' }
    }
}

Describe 'Test-MPAIGOV1054' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        $script:Categories = @{ value = @('AuditLogs', 'RiskyAgents', 'AgentRiskEvents' | ForEach-Object { @{ name = $_; properties = @{ categoryType = 'Logs' } } }) }
    }

    It 'passes when both agent categories go to a workspace' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return $script:Categories }
            @{ value = @(@{ properties = @{ workspaceId = 'w'; logs = @(@{ category = 'RiskyAgents'; enabled = $true }, @{ category = 'AgentRiskEvents'; enabled = $true }) } }) }
        }
        Test-MPAIGOV1054 | Should -Be $true
    }

    It 'fails Medium when an offered category is not exported' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return $script:Categories }
            @{ value = @(@{ properties = @{ workspaceId = 'w'; logs = @(@{ category = 'AuditLogs'; enabled = $true }, @{ category = 'RiskyAgents'; enabled = $true }) } }) }
        }
        Test-MPAIGOV1054 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'AgentRiskEvents \| Not exported' -and $Result -match 'RiskyAgents \| Exported' }
    }

    It 'skips when the tenant offers none of the required categories (issue #114)' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return @{ value = @(@{ name = 'AuditLogs'; properties = @{ categoryType = 'Logs' } }) } }
            @{ value = @() }
        }
        Test-MPAIGOV1054 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'offers none' }
    }

    It 'passes when the offered category is exported and notes the one not offered' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return @{ value = @(@{ name = 'RiskyAgents'; properties = @{ categoryType = 'Logs' } }) } }
            @{ value = @(@{ properties = @{ workspaceId = 'w'; logs = @(@{ category = 'RiskyAgents'; enabled = $true }) } }) }
        }
        Test-MPAIGOV1054 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Not offered in this tenant' }
    }

    It 'skips as not authorized on 403' {
        Mock Invoke-MtAzureRequest { $null }
        Test-MPAIGOV1054 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch '\(401 or 403\)' }
    }

    It 'skips as not authorized when only the diagnostic settings are denied' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return $script:Categories }
            $null
        }
        Test-MPAIGOV1054 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips with the error when Azure returns an error instead of a list' {
        Mock Invoke-MtAzureRequest { @{ error = @{ code = 'InternalServerError'; message = 'Boom' } } }
        Test-MPAIGOV1054 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq "Couldn't read the Microsoft Entra diagnostic settings." -and $null -ne $SkippedError
        }
    }

    It 'passes when allLogs goes to a destination' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return $script:Categories }
            @{ value = @(@{ properties = @{ storageAccountId = 's'; logs = @(@{ categoryGroup = 'allLogs'; enabled = $true }) } }) }
        }
        Test-MPAIGOV1054 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\.' -and $Result -cmatch '\| RiskyAgents \| Exported \|' -and $Result -cmatch '\| AgentRiskEvents \| Exported \|' }
    }

    It 'fails Medium for both categories when the only setting has no destination' {
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'Categories') { return $script:Categories }
            @{ value = @(@{ properties = @{ logs = @(@{ category = 'RiskyAgents'; enabled = $true }, @{ category = 'AgentRiskEvents'; enabled = $true }) } }) }
        }
        Test-MPAIGOV1054 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '^2 agent log categories are not exported' }
    }
}

Describe 'Test-MPAIGOV1055' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'tolerates missing AgentsInfo columns in the query (issue #69)' {
        Mock Invoke-MtGraphSecurityQuery { @() }
        $null = Test-MPAIGOV1055
        Should -Invoke Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'column_ifexists\("RawAgentInfo"' }
    }


    It 'fails Medium for auto-approve and untrusted processes' {
        Mock Invoke-MtGraphSecurityQuery { @(
                [pscustomobject]@{ Agent = 'Claude Code'; Vendor = 'Anthropic'; Version = '2'; Device = 'dev1'; Account = 'u1'; AutoApprove = 'true'; TrustedProcess = 'true' },
                [pscustomobject]@{ Agent = 'Tool'; Vendor = 'X'; Version = '1'; Device = 'dev2'; Account = 'u2'; AutoApprove = 'false'; TrustedProcess = 'false' },
                [pscustomobject]@{ Agent = 'Copilot CLI'; Vendor = 'GitHub'; Version = '1'; Device = 'dev1'; Account = 'u1'; AutoApprove = 'false'; TrustedProcess = 'true' }
            ) }
        Test-MPAIGOV1055 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 of 3' -and $Result -match 'acts without asking' -and $Result -match 'host process isn'
        }
    }

    It 'skips as partial when an agent reports neither setting (issue #113)' {
        Mock Invoke-MtGraphSecurityQuery { @(
                [pscustomobject]@{ Agent = 'Copilot CLI'; AutoApprove = 'false'; TrustedProcess = 'true' },
                [pscustomobject]@{ Agent = 'Ollama'; AutoApprove = ''; TrustedProcess = '' }
            ) }
        Test-MPAIGOV1055 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match "1 local agent\(s\) didn't report both" }
    }

    It 'reads AgentName or Name, whichever the tenant has (issue #80)' {
        Mock Invoke-MtGraphSecurityQuery { @() }
        Test-MPAIGOV1055
        Should -Invoke Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'column_ifexists\("AgentName", column_ifexists\("Name"' -and $Query -notmatch 'arg_max\(Timestamp, Name' }
    }

    It 'skips with Error when the query fails (issue #80)' {
        Mock Invoke-MtGraphSecurityQuery { throw "Failed to resolve scalar expression named 'Name'" }
        Test-MPAIGOV1055 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }

    It 'passes when every recorded local agent was removed' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'summarize Rows' } { @([pscustomobject]@{ Rows = 2 }) }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'summarize Rows' } { @() }
        Test-MPAIGOV1055 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Defender reports no local AI agents still on devices.' }
    }

    It 'passes when every local agent asks before acting and runs in a trusted process' {
        Mock Invoke-MtGraphSecurityQuery { @(
                [pscustomobject]@{ Agent = 'Copilot CLI'; AutoApprove = 'false'; TrustedProcess = 'true' },
                [pscustomobject]@{ Agent = 'Claude Code'; AutoApprove = 'false'; TrustedProcess = 'true' }
            ) }
        Test-MPAIGOV1055 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. None of the 2 local AI agent\(s\)' -and $Result -cnotmatch "didn't report" }
    }

    It 'skips as not authorized on a 403' {
        Mock Invoke-MtGraphSecurityQuery { throw 'Response status code does not indicate success: Forbidden (403)' }
        Test-MPAIGOV1055 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'ThreatHunting\.Read\.All' }
    }

    It 'skips when AgentsInfo is missing' {
        Mock Invoke-MtGraphSecurityQuery { throw "Failed to resolve table expression named 'AgentsInfo'" }
        Test-MPAIGOV1055 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^The AgentsInfo advanced hunting table isn't available" -and $SkippedCustomReason -cmatch 'Plan 2' }
    }

    It 'skips when AgentsInfo has no local agent record (issue #129)' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'summarize Rows' } { @([pscustomobject]@{ Rows = 0 }) }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'summarize Rows' } { @() }
        Test-MPAIGOV1055 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'no local agent records' }
    }

    It 'skips with Error when the local agent probe fails (issue #129)' {
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -match 'summarize Rows' } { throw 'Query timed out' }
        Mock Invoke-MtGraphSecurityQuery -ParameterFilter { $Query -notmatch 'summarize Rows' } { @() }
        Test-MPAIGOV1055 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}
