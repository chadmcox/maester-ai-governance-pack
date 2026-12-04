BeforeAll {
    # Stubs so the test needs neither a Graph sign-in nor the Graph module.
    function Get-MgContext {}
    function Connect-MgGraph { param([string[]]$Scopes, [switch]$NoWelcome) }
    function Invoke-MgGraphRequest { param([string]$Method, [string]$Uri, [string]$OutputType) }

    $script:Tool = "$PSScriptRoot/../tools/Get-AgentUsageReport.ps1"
}

Describe 'Get-AgentUsageReport' {
    BeforeEach {
        Mock Get-MgContext { [pscustomobject]@{ Scopes = @('CopilotPackages.Read.All') } }
        Mock Connect-MgGraph {}
        Mock Write-Host {}
        Mock Write-Warning {}
        Mock Invoke-MgGraphRequest {
            if ($Uri -match 'spendingPolicies') {
                return [pscustomobject]@{ value = @(
                        [pscustomobject]@{ '@odata.type' = '#microsoft.graph.allUsersSpendingPolicy'; status = 'enabled' }
                        [pscustomobject]@{ '@odata.type' = '#microsoft.graph.selectedGroupsSpendingPolicy'; status = 'disabled' }) }
            }
            if ($Uri -match '/packages/used$') { return [pscustomobject]@{ activeUsers = 3; totalSessions = 5; lastUsedDateTime = '2026-12-01T00:00:00Z' } }
            if ($Uri -match '/packages/broken$') { throw 'Forbidden' }
            [pscustomobject]@{ value = @(
                    [pscustomobject]@{ id = 'used'; type = 'lob'; isBlocked = $false }
                    [pscustomobject]@{ id = 'broken'; type = 'shared'; isBlocked = $false }
                    [pscustomobject]@{ id = 'ms'; type = 'firstParty' }) }
        }
    }

    It 'returns usage for tenant-built agents and leaves unread values empty' {
        $Rows = @(& $Tool)
        $Rows.Count | Should -Be 2
        $Rows[0].ActiveUsers30Days | Should -Be 3
        $Rows[0].RunTimeHours30Days | Should -BeNullOrEmpty
        $Rows[1].ActiveUsers30Days | Should -BeNullOrEmpty
        $Rows[1].DetailRead | Should -BeFalse
        Should -Invoke Write-Host -ParameterFilter { $Object -match '1 for all users, 0 for selected groups' }
    }

    It 'still reports usage when spending policies cannot be read' {
        Mock Invoke-MgGraphRequest { throw 'Forbidden' } -ParameterFilter { $Uri -match 'spendingPolicies' }
        @(& $Tool).Count | Should -Be 2
        Should -Invoke Write-Warning -Times 1 -Exactly
    }

    It 'only sends GET requests' {
        & $Tool | Out-Null
        Should -Invoke Invoke-MgGraphRequest -Times 0 -ParameterFilter { $Method -ne 'GET' }
    }
}
