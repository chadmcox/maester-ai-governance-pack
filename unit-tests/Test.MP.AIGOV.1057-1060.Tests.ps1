BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPowerPlatformSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotStudioAgent.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1057.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1058.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1059.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1060.ps1"

    # Mocks Azure Resource Graph: one list for the environments query, one for the agents query.
    if (-not (Get-Command Get-MtTenantContext -ErrorAction SilentlyContinue)) { function Get-MtTenantContext { param($Service, $Environment) } }

    function Set-Inventory([object[]]$Environments, [object[]]$Agents, [string]$Cloud = 'Commercial') {
        $script:Envs = $Environments
        $script:Bots = $Agents
        $script:Cloud = $Cloud
        Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = $script:Cloud } }
        Mock Invoke-MtAzureResourceGraphRequest {
            if ($Query -match 'powerplatform/environments') { return $script:Envs }
            if ($Query -match 'copilotstudio/agents') { return $script:Bots }
            throw "Unexpected query in test: $Query"
        }
    }
    function New-Env([string]$Id, [string]$Type = 'Production', $Managed = $true) {
        @{ environmentId = $Id; environmentName = "Env $Id"; environmentType = $Type; isManaged = $Managed; environmentGroup = '' }
    }
    function New-Agent([string]$Name, [string]$EnvId = 'e1', [string]$Auth = 'Microsoft Entra', [string]$Published = '2026-11-01T00:00:00Z', [bool]$Tenant = $false, $Connectors = $null) {
        @{ id = "/x/$Name"; agentId = $Name; displayName = $Name; environmentId = $EnvId; ownerId = 'owner1'; createdIn = 'Copilot Studio'
           authentication = $Auth; lastPublishedAt = $Published; channels = @('Teams'); entireTenant = $Tenant; connectors = $Connectors; isQuarantined = $false }
    }
    function New-Connector([string]$Provider, [bool]$Enabled = $true) {
        @(@{ connectorId = 'shared_sharepointonline'; operations = @(@{ operationId = 'GetItems'; isEnabled = $Enabled; connectionProvider = $Provider; usedAs = 'Tool' }) })
    }
}

Describe 'Get-AIGovCopilotStudioAgent' {
    It 'returns $null when no environment is visible' {
        Set-Inventory -Environments @() -Agents @()
        $null -eq (Get-AIGovCopilotStudioAgent) | Should -Be $true
    }
    It 'returns agents and environments when visible' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a1')
        $Inventory = Get-AIGovCopilotStudioAgent
        $Inventory.Agents.Count | Should -Be 1
        $Inventory.Environments.Count | Should -Be 1
    }
    It 'keeps id and orders by it so Resource Graph can page past 1,000 rows (issue #128)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @()
        $null = Get-AIGovCopilotStudioAgent
        Should -Invoke Invoke-MtAzureResourceGraphRequest -Times 2 -ParameterFilter { $Query -match '\| project id,' -and $Query -match '\| order by id asc' }
    }
}

Describe 'Shared skip behavior (1057-1060)' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'skips <Name> when the inventory is not visible' -ForEach @(
        @{ Name = '1057'; Run = { Test-MPAIGOV1057 } }, @{ Name = '1058'; Run = { Test-MPAIGOV1058 } },
        @{ Name = '1059'; Run = { Test-MPAIGOV1059 } }, @{ Name = '1060'; Run = { Test-MPAIGOV1060 } }
    ) {
        Set-Inventory -Environments @() -Agents @()
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't see the Power Platform inventory" }
    }

    It 'skips <Name> when Resource Graph fails' -ForEach @(
        @{ Name = '1057'; Run = { Test-MPAIGOV1057 } }, @{ Name = '1058'; Run = { Test-MPAIGOV1058 } },
        @{ Name = '1059'; Run = { Test-MPAIGOV1059 } }, @{ Name = '1060'; Run = { Test-MPAIGOV1060 } }
    ) {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't query Azure Resource Graph for the Power Platform inventory" -and $null -ne $SkippedError }
    }

    It 'passes <Name> when there are no agents' -ForEach @(
        @{ Name = '1057'; Run = { Test-MPAIGOV1057 } }, @{ Name = '1058'; Run = { Test-MPAIGOV1058 } },
        @{ Name = '1059'; Run = { Test-MPAIGOV1059 } }, @{ Name = '1060'; Run = { Test-MPAIGOV1060 } }
    ) {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @()
        & $Run | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. (None|All) of the 0 published|^Well done\. All 0 published' }
    }
}

Describe 'Test-MPAIGOV1057' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails High for a published agent with no authentication' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'open' -Auth 'None'), (New-Agent 'ok'))
        Test-MPAIGOV1057 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'open' -and $Result -notmatch '\| ok ' }
    }
    It 'ignores an unpublished draft with no authentication' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'draft' -Auth 'None' -Published '')
        Test-MPAIGOV1057 | Should -Be $true
    }
    It 'skips as partial when a Copilot Studio agent has no authentication value (issue #115)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'blank' -Auth ''), (New-Agent 'ok'))
        Test-MPAIGOV1057 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'blank' }
    }
    It 'names and does not judge an Agent Builder agent with no authentication value' {
        $Builder = New-Agent 'builder' -Auth ''
        $Builder.createdIn = 'Microsoft Copilot Agent Builder'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Builder, (New-Agent 'ok'))
        Test-MPAIGOV1057 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'None of the 1 ' -and $Result -match 'Not judged.*builder' }
    }
}

Describe 'Test-MPAIGOV1058' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails Medium for a published agent shared with the whole tenant' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'wide' -Tenant $true), (New-Agent 'narrow'))
        Test-MPAIGOV1058 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'wide' }
    }
    It 'skips as partial when an agent has no sharing value (issue #115)' {
        $Blank = New-Agent 'blank'
        $Blank.entireTenant = $null
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Blank, (New-Agent 'ok'))
        Test-MPAIGOV1058 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'blank' }
    }
    It 'ignores an unpublished agent shared with the whole tenant' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'wide' -Tenant $true -Published '')
        Test-MPAIGOV1058 | Should -Be $true
    }
}

Describe 'Test-MPAIGOV1059' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails for an enabled operation on a maker connection' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'maker' -Connectors (New-Connector 'Maker'))
        Test-MPAIGOV1059 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '^Found 1 of 1 published' -and $Result -match 'shared_sharepointonline' }
    }
    It 'passes when the end user provides the connection' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'user' -Connectors (New-Connector 'User'))
        Test-MPAIGOV1059 | Should -Be $true
    }
    It 'passes for the live end-user value (issue #90)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'user' -Connectors (New-Connector 'End user'))
        Test-MPAIGOV1059 | Should -Be $true
    }
    It 'fails for a provider value it does not know' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'odd' -Connectors (New-Connector 'Author'))
        Test-MPAIGOV1059 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '\| Author \|' }
    }
    It 'fails when a maker connection ID is shared, whatever the provider says' {
        $Connectors = @(New-Connector 'User')
        $Connectors[0].operations[0].connectionIdSharedByMaker = '11112222-3333-4444-5555-666677778888'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'shared' -Connectors $Connectors)
        Test-MPAIGOV1059 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '\| shared \|' -and $Result -cmatch '\| User \|' }
    }
    It 'skips as partial when an enabled operation has no provider' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'blank' -Connectors (New-Connector ''))
        Test-MPAIGOV1059 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'no connection provider' -and $SkippedCustomReason -match 'blank' }
    }
    It 'skips as partial when the operation list is capped' {
        $Agent = New-Agent 'big' -Connectors (New-Connector 'User')
        $Agent.capabilitiesCounts = @{ distinctPowerPlatformConnectors = 1; distinctPowerPlatformConnectorsOperations = 201 }
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Agent)
        Test-MPAIGOV1059 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'big' }
    }
    It 'passes when every configured operation is listed' {
        $Agent = New-Agent 'all' -Connectors (New-Connector 'User')
        $Agent.capabilitiesCounts = @{ distinctPowerPlatformConnectors = 1; distinctPowerPlatformConnectorsOperations = 1 }
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Agent)
        Test-MPAIGOV1059 | Should -Be $true
    }
    It 'ignores a disabled maker operation' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'off' -Connectors (New-Connector 'Maker' -Enabled $false))
        Test-MPAIGOV1059 | Should -Be $true
    }
    It 'passes for an agent with no connectors' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'none')
        Test-MPAIGOV1059 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. None of the 1 published Copilot Studio agent' }
    }
    It 'skips as partial when 200 or more operations are listed and no count is returned' {
        $Operations = @(1..200 | ForEach-Object { @{ operationId = "op$_"; isEnabled = $true; connectionProvider = 'User'; usedAs = 'Tool' } })
        $Agent = New-Agent 'many' -Connectors @(@{ connectorId = 'shared_sharepointonline'; operations = $Operations })
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Agent)
        Test-MPAIGOV1059 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -cmatch '^Partial check: ' -and $SkippedCustomReason -cmatch "didn't list every connector operation of 1 published agent\(s\): many" }
    }
}

Describe 'Test-MPAIGOV1060' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails for the default environment' {
        Set-Inventory -Environments @(New-Env 'd1' -Type 'Default' -Managed $true) -Agents @(New-Agent 'a' -EnvId 'd1')
        Test-MPAIGOV1060 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '^Found 1 of 1 published' -and $Result -match 'default environment' }
    }
    It 'fails for an unmanaged environment' {
        Set-Inventory -Environments @(New-Env 'e1' -Managed $false) -Agents @(New-Agent 'a')
        Test-MPAIGOV1060 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'not managed' }
    }
    It 'passes for a managed non-default environment' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Test-MPAIGOV1060 | Should -Be $true
    }
    It 'skips as partial, not pass or fail, when an environment has no isManaged value (issue #69)' {
        Set-Inventory -Environments @(New-Env 'e1' -Managed $null) -Agents @(New-Agent 'a')
        Test-MPAIGOV1060 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' }
    }

    It 'skips as partial when the agent environment is not in the inventory (issue #69)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a' -EnvId 'gone')
        Test-MPAIGOV1060 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' }
    }
}

Describe 'US government clouds (1057-1060, issue #116)' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'skips <Name> as partial in GCC High when there are no findings' -ForEach @(
        @{ Name = '1057'; Run = { Test-MPAIGOV1057 } }, 
        @{ Name = '1058'; Run = { Test-MPAIGOV1058 } }, 
        @{ Name = '1059'; Run = { Test-MPAIGOV1059 } }, 
        @{ Name = '1060'; Run = { Test-MPAIGOV1060 } }
    ) {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a') -Cloud 'GCCHigh'
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'Agent Builder' }
    }

    It 'skips <Name> in DoD with a reason' -ForEach @(
        @{ Name = '1057'; Run = { Test-MPAIGOV1057 } }, 
        @{ Name = '1058'; Run = { Test-MPAIGOV1058 } }, 
        @{ Name = '1059'; Run = { Test-MPAIGOV1059 } }, 
        @{ Name = '1060'; Run = { Test-MPAIGOV1060 } }
    ) {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @() -Cloud 'DoD'
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'In DoD' }
    }

    It 'still fails in GCC and names what was left out' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'open' -Auth 'None') -Cloud 'GCC'
        Test-MPAIGOV1057 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'open' -and $Result -match 'In GCC the Power Platform inventory' }
    }
}
