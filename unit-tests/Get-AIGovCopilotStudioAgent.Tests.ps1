# Dev-only Pester unit tests for Get-AIGovCopilotStudioAgent (issue #60). More cases are in
# Test.MP.AIGOV.1057-1060.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotStudioAgent.ps1"
    if (-not (Get-Command Get-MtTenantContext -ErrorAction SilentlyContinue)) { function Get-MtTenantContext { param($Service, $Environment) } }

    function Set-Inventory([object[]]$Agents) {
        $script:Bots = $Agents
        Mock Invoke-MtAzureResourceGraphRequest {
            if ($Query -match 'powerplatform/environments') { return @([pscustomobject]@{ id = '/e1'; environmentId = 'e1' }) }
            if ($Query -match 'copilotstudio/agents') { return $script:Bots }
            throw "Unexpected query in test: $Query"
        }
    }
}

Describe 'Get-AIGovCopilotStudioAgent' {
    It 'drops null agent rows' {
        Set-Inventory @($null, [pscustomobject]@{ id = '/a1'; agentId = 'a1' })
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = 'Commercial' } }
        $Inventory = Get-AIGovCopilotStudioAgent
        @($Inventory.Agents).agentId | Should -Be @('a1')
    }

    It 'sets no coverage gap in <Cloud>' -ForEach @(
        @{ Cloud = 'Commercial' }
        @{ Cloud = '' }
    ) {
        Set-Inventory @()
        $script:Cloud = $Cloud
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = $script:Cloud } }
        (Get-AIGovCopilotStudioAgent).CoverageGap | Should -BeNullOrEmpty
    }

    It 'sets no coverage gap when the tenant context cannot be read' {
        Set-Inventory @()
        Mock Get-MtTenantContext { throw 'not connected' }
        (Get-AIGovCopilotStudioAgent).CoverageGap | Should -BeNullOrEmpty
    }

    It 'names the agent types the inventory leaves out in <Cloud>' -ForEach @(
        @{ Cloud = 'GCC' }
        @{ Cloud = 'GCCHigh' }
    ) {
        Set-Inventory @()
        $script:Cloud = $Cloud
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = $script:Cloud } }
        (Get-AIGovCopilotStudioAgent).CoverageGap | Should -BeExactly (
            "In $Cloud the Power Platform inventory leaves out agents on the Microsoft Copilot and Copilot Chat harnesses and agents created in Microsoft 365 Copilot Agent Builder, so those weren't evaluated."
        )
    }

    It 'says no agents are evaluated in DoD' {
        Set-Inventory @()
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = 'DoD' } }
        (Get-AIGovCopilotStudioAgent).CoverageGap | Should -BeExactly (
            "In DoD the Power Platform inventory includes no agents (Standard, Microsoft Copilot or Copilot Chat harness, or Agent Builder), so agents weren't evaluated."
        )
    }

    It 'leaves a Resource Graph error to the caller' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        { Get-AIGovCopilotStudioAgent } | Should -Throw -ExpectedMessage 'not connected'
    }
}
