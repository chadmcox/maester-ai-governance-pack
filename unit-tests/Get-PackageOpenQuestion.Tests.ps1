BeforeAll {
    # Stubs so the test needs neither a Graph sign-in nor the Graph module.
    function Get-MgContext {}
    function Connect-MgGraph { param([string[]]$Scopes, [switch]$NoWelcome) }
    function Invoke-MgGraphRequest { param([string]$Method, [string]$Uri, [string]$OutputType) }

    $script:Tool = "$PSScriptRoot/../tools/Get-PackageOpenQuestion.ps1"
}

Describe 'Get-PackageOpenQuestion' {
    BeforeEach {
        Mock Get-MgContext {}
        Mock Connect-MgGraph {}
        Mock Write-Host {}
        Mock Invoke-MgGraphRequest {
            if ($Uri -match '\$filter=') {
                return [pscustomobject]@{ value = @(
                        [pscustomobject]@{ id = 'p1'; displayName = 'Agent with skill'; type = 'custom'; elementTypes = @('DeclarativeCopilots', 'AgentSkills') }
                        [pscustomobject]@{ id = 'p9'; displayName = 'Tool only'; type = 'lob'; elementTypes = @('AgentConnectors') }
                    )
                }
            }
            if ($Uri -match '/packages/p1$') {
                return [pscustomobject]@{ displayName = 'Agent with skill'; type = 'custom'; owners = @([pscustomobject]@{ resourceType = 'user'; resourceId = 'u1' }) }
            }
            if ($Uri -match '/packages/p2$') {
                return [pscustomobject]@{ displayName = 'No owner'; type = 'shared' }
            }
            if ($Uri -match '/packages/p9$') {
                return [pscustomobject]@{ displayName = 'Tool only'; type = 'lob'; owners = @() }
            }
            if ($Uri -match 'page2') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 'p2'; displayName = 'No owner'; type = 'shared' }) }
            }
            [pscustomobject]@{
                value             = @([pscustomobject]@{ id = 'p1'; displayName = 'Agent with skill'; type = 'custom' })
                '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/page2'
            }
        }
    }

    It 'returns the packages only the tool filter found, and owners across pages' {
        $Rows = @(& $Tool)
        $Rows.Count | Should -Be 4
        $Rows[0].DisplayName | Should -Be 'Tool only'
        $Rows[0].Question | Should -Be 'Missed by unfiltered list'
        $Rows[1].Detail | Should -Be 'user:u1'
        $Rows[2].Detail | Should -Be '(none returned)'
        $Rows[3].DisplayName | Should -Be 'Tool only'
    }

    It 'signs in only when the current session lacks the permission' {
        & $Tool | Out-Null
        Should -Invoke Connect-MgGraph -Times 1 -Exactly
        Mock Get-MgContext { [pscustomobject]@{ Scopes = @('CopilotPackages.Read.All') } }
        & $Tool | Out-Null
        Should -Invoke Connect-MgGraph -Times 1 -Exactly
    }

    It 'only sends GET requests, to the version asked for' {
        & $Tool -ApiVersion beta | Out-Null
        Should -Invoke Invoke-MgGraphRequest -Times 0 -ParameterFilter { $Method -ne 'GET' }
        Should -Invoke Invoke-MgGraphRequest -Times 1 -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/beta/copilot/admin/catalog/packages' }
    }
}
