# Regression tests for issue #160: agents whose environmentId isn't in the returned environment inventory must be
# disclosed, and a run with no finding must not pass while some agents went unassessed.
BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPowerPlatformSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotStudioAgent.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovPowerPlatformGet.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1089.ps1"

    if (-not (Get-Command Get-MtTenantContext -ErrorAction SilentlyContinue)) { function Get-MtTenantContext { param($Service, $Environment) } }

    function Set-UnresolvedInventory([object[]]$Environments, [object[]]$Agents) {
        $script:UEnvs = $Environments
        $script:UBots = $Agents
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = 'Commercial' } }
        Mock Invoke-MtAzureResourceGraphRequest {
            if ($Query -match 'powerplatform/environments') { return $script:UEnvs }
            if ($Query -match 'copilotstudio/agents') { return $script:UBots }
            throw "Unexpected query in test: $Query"
        }
    }
    function New-UEnv([string]$Id) { @{ id = "/e/$Id"; environmentId = $Id; environmentName = "Env $Id"; environmentType = 'Production' } }
    function New-UBot([string]$Name, [string]$EnvId) { @{ id = "/a/$Name"; agentId = $Name; displayName = $Name; environmentId = $EnvId } }
    function New-UCapped([string]$EnvId) {
        [pscustomobject]@{ environmentId = $EnvId; currencyAllocations = @([pscustomobject]@{ currencyType = 'MCSMessages'; allocated = 5000
                    enforcementRules = @([pscustomobject]@{ ruleType = 'TenantPool'; enabled = $false }) }) }
    }
}

Describe 'Test-MPAIGOV1089 unresolved agent environments (issue #160)' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtGraphRequest { @() }
    }
    It 'skips as partial instead of passing when an agent names an environment the inventory did not return' {
        Set-UnresolvedInventory -Environments @(New-UEnv 'e1') -Agents @((New-UBot 'a' 'e1'), (New-UBot 'b' 'e9'), (New-UBot 'c' 'E9'))
        Mock Invoke-AIGovPowerPlatformGet { , @(New-UCapped 'e1') }
        Test-MPAIGOV1089 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and
            $SkippedCustomReason -match "2 Copilot Studio agent\(s\) weren't assessed" -and $SkippedCustomReason -match '1 unresolved environment ID\(s\): e9'
        }
    }
    It 'still fails on a real finding, and discloses the unassessed agents' {
        Set-UnresolvedInventory -Environments @(New-UEnv 'e1') -Agents @((New-UBot 'a' 'e1'), (New-UBot 'b' 'e9'))
        Mock Invoke-AIGovPowerPlatformGet { , @() }
        Test-MPAIGOV1089 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Env e1' -and $Result -match "1 Copilot Studio agent\(s\) weren't assessed" -and $Result -match 'e9'
        }
    }
    It 'does not pass when every agent is in an unresolved environment' {
        Set-UnresolvedInventory -Environments @(New-UEnv 'e1') -Agents @(New-UBot 'b' 'e9')
        Mock Invoke-AIGovPowerPlatformGet { throw 'should not be called' }
        Test-MPAIGOV1089 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check: no returned environment holds Copilot Studio agents' -and $SkippedCustomReason -match 'e9' }
    }
    It 'counts agents with no environment ID as unassessed' {
        Set-UnresolvedInventory -Environments @(New-UEnv 'e1') -Agents @((New-UBot 'a' 'e1'), (New-UBot 'b' ''))
        Mock Invoke-AIGovPowerPlatformGet { , @(New-UCapped 'e1') }
        Test-MPAIGOV1089 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match '1 with no environment ID' }
    }
    It 'still passes when every agent is in a returned, capped environment' {
        Set-UnresolvedInventory -Environments @((New-UEnv 'e1'), (New-UEnv 'e2')) -Agents @((New-UBot 'a' 'e1'), (New-UBot 'b' 'e2'))
        Mock Invoke-AIGovPowerPlatformGet { , @((New-UCapped 'e1'), (New-UCapped 'e2')) }
        Test-MPAIGOV1089 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -notmatch "weren't assessed" }
    }
}
