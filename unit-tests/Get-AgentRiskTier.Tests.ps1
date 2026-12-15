BeforeAll {
    # Stubs so the test needs no sign-in and no Graph or Maester module.
    function Get-MgContext {}
    function Connect-MgGraph { param([string[]]$Scopes, [switch]$NoWelcome) }
    function Invoke-MgGraphRequest { param([string]$Method, [string]$Uri, [string]$Body, [string]$ContentType, [string]$OutputType) }
    function Invoke-MtAzureResourceGraphRequest { [CmdletBinding()] param([string]$Query) }

    $script:Tool = "$PSScriptRoot/../tools/Get-AgentRiskTier.ps1"

    function New-Package([string]$Id, [string]$AvailableTo = 'allowedForSome', [string]$Type = 'lob', [bool]$Blocked = $false) {
        [pscustomobject]@{ id = $Id; displayName = "Agent $Id"; type = $Type; availableTo = $AvailableTo; deployedTo = 'acquiredForNone'; isBlocked = $Blocked }
    }
}

Describe 'Get-AgentRiskTier' {
    BeforeEach {
        Mock Get-MgContext { [pscustomobject]@{ Scopes = @('CopilotPackages.Read.All', 'ThreatHunting.Read.All') } }
        Mock Connect-MgGraph {}
        Mock Write-Warning {}
        Mock Invoke-MtAzureResourceGraphRequest {
            [pscustomobject]@{ entraAgentId = 'id-high'; orchestration = 'Generative'; connectors = $null; webSearch = $true }
            [pscustomobject]@{ entraAgentId = 'id-gen'; orchestration = 'Generative'; connectors = $null; webSearch = $false }
            [pscustomobject]@{ entraAgentId = 'id-low'; orchestration = 'Classic'; connectors = $null; webSearch = $false }
            [pscustomobject]@{ entraAgentId = 'id-data'; orchestration = 'Classic'; webSearch = $false
                connectors = @([pscustomobject]@{ connectorId = 'c'; operations = @([pscustomobject]@{ isEnabled = $true; connectionProvider = 'Maker' }) }) }
        }
        Mock Invoke-MgGraphRequest {
            if ($Uri -match '/packages/tool$') {
                $Definition = '{"toolSource":{"remoteMcpServer":{"mcpToolDescription":{"tools":[{"name":"t","annotations":{"destructiveHint":true}}]}}}}'
                return [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentConnectors'; elements = @([pscustomobject]@{ definition = $Definition }) }) }
            }
            if ($Uri -match '/packages/broken$') { throw 'Forbidden' }
            if ($Uri -match '/packages/(high|low|data|blocked|gen)$') {
                $Id = if ($Matches[1] -eq 'blocked') { 'low' } else { $Matches[1] }
                return [pscustomobject]@{ agentIdentityId = "id-$Id" }
            }
            [pscustomobject]@{ value = @(
                    (New-Package 'high' -AvailableTo 'allowedForAll'), (New-Package 'gen' -AvailableTo 'allowedForAll'), (New-Package 'low'), (New-Package 'data'), (New-Package 'tool'),
                    (New-Package 'broken'), (New-Package 'blocked' -AvailableTo 'allowedForAll' -Blocked $true), (New-Package 'ms' -Type 'firstParty')) }
        }
    }

    It 'suggests High, Medium, Low and Unknown from the signals, for tenant-built agents only' {
        $Rows = @(& $Tool) | Group-Object PackageId -AsHashTable
        $Rows.Keys.Count | Should -Be 7
        $Rows['gen'].SuggestedTier | Should -Be 'Medium'
        $Rows['gen'].Autonomy | Should -Be 'generative orchestration'
        $Rows['high'].SuggestedTier | Should -Be 'High'
        $Rows['low'].SuggestedTier | Should -Be 'Low'
        $Rows['data'].SuggestedTier | Should -Be 'Medium'
        $Rows['data'].Data | Should -Be 'connectors; maker credentials'
        $Rows['tool'].SuggestedTier | Should -Be 'Medium'
        $Rows['tool'].Autonomy | Should -Be 'destructive tool'
        $Rows['tool'].NotRead | Should -Be 'inventory'
        $Rows['broken'].SuggestedTier | Should -Be 'Unknown'
        $Rows['broken'].NotRead | Should -Be 'inventory; package detail'
        $Rows['blocked'].ReachesEveryone | Should -BeFalse
    }

    It 'treats <Provider> <Shared> as maker credentials: <Maker>, not read: <NotRead>' -ForEach @(
        @{ Provider = 'Unknown value'; Shared = ''; Maker = $true; NotRead = $false }
        @{ Provider = ''; Shared = 'conn-1'; Maker = $true; NotRead = $false }
        @{ Provider = 'End user'; Shared = ''; Maker = $false; NotRead = $false }
        @{ Provider = 'User'; Shared = ''; Maker = $false; NotRead = $false }
        @{ Provider = ''; Shared = ''; Maker = $false; NotRead = $true }
    ) {
        $FixtureProvider = $Provider
        $FixtureShared = $Shared
        Mock Invoke-MtAzureResourceGraphRequest {
            [pscustomobject]@{ entraAgentId = 'id-data'; orchestration = 'Classic'; webSearch = $false
                connectors = @([pscustomobject]@{ connectorId = 'c'; operations = @([pscustomobject]@{ isEnabled = $true; connectionProvider = $FixtureProvider; connectionIdSharedByMaker = $FixtureShared }) }) }
        }
        $Row = @(& $Tool) | Where-Object PackageId -EQ 'data'
        ($Row.Data -match 'maker credentials') | Should -Be $Maker
        ($Row.NotRead -match 'connection provider') | Should -Be $NotRead
    }

    It 'never says Low when the inventory cannot be read' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'no access' }
        $Rows = @(& $Tool)
        @($Rows | Where-Object SuggestedTier -EQ 'Low').Count | Should -Be 0
        Should -Invoke Write-Warning -Times 1 -Exactly
    }

    It 'only sends GET requests for the tiers' {
        & $Tool | Out-Null
        Should -Invoke Invoke-MgGraphRequest -Times 0 -ParameterFilter { $Method -ne 'GET' }
    }

    It 'lists local agents from one hunting query with -LocalAgent' {
        Mock Invoke-MgGraphRequest { [pscustomobject]@{ results = @([pscustomobject]@{ AgentId = 'a1'; Agent = 'Local'; Device = 'd'; AutoApprove = 'true'; TrustedProcess = 'true' }) } }
        $Rows = @(& $Tool -LocalAgent)
        $Rows[0].AutoApprove | Should -Be 'true'
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Uri -match 'runHuntingQuery$' }
    }
}
