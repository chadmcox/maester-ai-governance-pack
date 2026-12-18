BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPowerPlatformSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotStudioAgent.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotSetting.ps1"
    foreach ($Id in 1061..1067) { . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.$Id.ps1" }

    # Az.Accounts may not be installed where these tests run, so Mock needs a command to replace.
    if (-not (Get-Command Get-AzAccessToken -ErrorAction SilentlyContinue)) { function Get-AzAccessToken { param($ResourceUrl) } }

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
    function New-Env([string]$Id, [string]$Type = 'Production', $Managed = $true, [string]$Group = 'g1') {
        @{ environmentId = $Id; environmentName = "Env $Id"; environmentType = $Type; isManaged = $Managed; environmentGroup = ''; environmentGroupId = $Group }
    }
    function New-Agent([string]$Name, [string]$EnvId = 'e1', [string]$Owner = 'o1', [string]$Published = '2026-11-01T00:00:00Z', $Channels = @('Teams'), $ManagedSolution = $true, $WebSearch = $false, [string]$Identity = 'i1') {
        @{ id = "/x/$Name"; agentId = $Name; displayName = $Name; environmentId = $EnvId; ownerId = $Owner; authentication = 'Microsoft Entra'
           lastPublishedAt = $Published; channels = $Channels; entireTenant = $false; connectors = $null; managedSolution = $ManagedSolution; webSearchKnowledge = $WebSearch; entraAgentId = $Identity }
    }
}

Describe 'Get-AIGovCopilotSetting' {
    It 'returns the settings from the API' {
        Mock Get-AzAccessToken { [pscustomobject]@{ Token = 'tok' } }
        Mock Invoke-RestMethod { @{ results = @(@{ settingName = 'A'; value = $true }, @{ settingName = 'B'; value = $false }) } }
        $Settings = Get-AIGovCopilotSetting -EnvironmentId 'e1'
        $Settings.Count | Should -Be 2
        Should -Invoke Invoke-RestMethod -Times 1 -ParameterFilter { $Uri -match 'copilotgovernance/environments/e1/settings\?api-version=2024-10-01' }
    }
    It 'returns $null for 403 and 404' {
        Mock Get-AzAccessToken { [pscustomobject]@{ Token = 'tok' } }
        Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 403 (Forbidden).' }
        $null -eq (Get-AIGovCopilotSetting -EnvironmentId 'e1') | Should -Be $true
        Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 404 (Not Found).' }
        $null -eq (Get-AIGovCopilotSetting -EnvironmentId 'e1') | Should -Be $true
    }
    It 'rethrows other errors' {
        Mock Get-AzAccessToken { [pscustomobject]@{ Token = 'tok' } }
        Mock Invoke-RestMethod { throw 'boom' }
        { Get-AIGovCopilotSetting -EnvironmentId 'e1' } | Should -Throw
    }
}

Describe 'Test-MPAIGOV1061' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'skips, and does not call the owner deleted, when the ID is another kind of object (issue #69)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest {
            if ([string]$RelativeUri -like 'users/*') { throw 'Request_ResourceNotFound: 404' }
            @{ id = 'o1'; '@odata.type' = '#microsoft.graph.group' }
        }
        Test-MPAIGOV1061 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match "isn't a user" }
    }
    It 'passes when every owner is active' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { @{ id = 'o1'; accountEnabled = $true } }
        Test-MPAIGOV1061 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 published Copilot Studio agent\(s\) checked have an active owner' }
    }
    It 'skips as partial when one owner cannot be read and the rest are active (issue #78)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a' -Owner 'o1'), (New-Agent 'b' -Owner 'o2'))
        Mock Invoke-MtGraphRequest { throw 'unexpected lookup' }
        Mock Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'users/o1' } { @{ id = 'o1'; accountEnabled = $true } }
        Mock Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'users/o2' } { throw '503 Service Unavailable' }
        Test-MPAIGOV1061 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match "owner of 1 agent" }
    }
    It 'fails for a disabled owner' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { @{ id = 'o1'; accountEnabled = $false } }
        Test-MPAIGOV1061 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '^Found 1 of 1 published' -and $Result -cmatch '\| Disabled \|' }
    }
    It 'fails for a deleted owner (404)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { throw 'Request_ResourceNotFound: 404' }
        Test-MPAIGOV1061 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Missing' }
    }
    It 'fails for an agent with no owner' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a' -Owner '')
        Mock Invoke-MtGraphRequest { @{ accountEnabled = $true } }
        Test-MPAIGOV1061 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No owner' }
    }
    It 'skips when no owner can be read' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { throw 'Forbidden 403' }
        Test-MPAIGOV1061 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read any agent owner in Microsoft Graph" }
    }
    It 'passes when there are no published agents' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'draft' -Published '')
        Test-MPAIGOV1061 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'No published Copilot Studio agents were found.' }
    }
}

Describe 'Test-MPAIGOV1062' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'passes for approved channels' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a' -Channels @('Teams', 'SharePoint'))
        Test-MPAIGOV1062 | Should -Be $true
    }
    It 'fails for a channel that is not approved' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a' -Channels @('Teams', 'Direct Line Channels'))
        Test-MPAIGOV1062 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Direct Line Channels' -and $Result -notmatch '\| Teams ' }
    }
    It 'accepts a channel added to the approved list, with wildcards' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a' -Channels @('Direct Line Channels'))
        Test-MPAIGOV1062 -ApprovedChannels @('Direct*') | Should -Be $true
    }
    It 'skips with an empty approved list' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Test-MPAIGOV1062 -ApprovedChannels @() | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Set AIGOV\.ApprovedAgentChannels' }
        Should -Invoke Invoke-MtAzureResourceGraphRequest -Times 0
    }
    It 'ignores draft agents' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'draft' -Published '' -Channels @('Facebook')), (New-Agent 'a'))
        Test-MPAIGOV1062 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 published Copilot Studio agent\(s\) only use approved channels' }
    }
    It 'skips as partial when a published agent has <Case> channels' -ForEach @{ Case = 'null'; Value = $null }, @{ Case = 'empty'; Value = @() } {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'none' -Channels $Value)
        Test-MPAIGOV1062 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'no channels' }
    }
}

Describe 'Test-MPAIGOV1063' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'skips as partial when an unmanaged agent''s environment is not listed (issue #130)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a'), (New-Agent 'lost' -EnvId 'gone' -ManagedSolution $false))
        Test-MPAIGOV1063 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'lost' }
    }
    It 'passes when the agent in the unlisted environment is managed' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a'), (New-Agent 'lost' -EnvId 'gone' -ManagedSolution $true))
        Test-MPAIGOV1063 | Should -Be $true
    }
    It 'fails Low for an unmanaged agent in Production' {
        Set-Inventory -Environments @(New-Env 'e1' -Type 'Production') -Agents @(New-Agent 'a' -ManagedSolution $false)
        Test-MPAIGOV1063 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' }
    }
    It 'passes for a managed agent in Production' {
        Set-Inventory -Environments @(New-Env 'e1' -Type 'Production') -Agents @(New-Agent 'a' -ManagedSolution $true)
        Test-MPAIGOV1063 | Should -Be $true
    }
    It 'ignores unmanaged agents outside Production' {
        Set-Inventory -Environments @(New-Env 'e1' -Type 'Developer') -Agents @(New-Agent 'dev' -ManagedSolution $false)
        Test-MPAIGOV1063 | Should -Be $true
    }
    It 'skips as partial when a Copilot Studio agent in Production has no value (issue #115)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'blank' -ManagedSolution $null)
        Test-MPAIGOV1063 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'blank' }
    }
    It 'names and does not judge an Agent Builder agent with no value' {
        $Builder = New-Agent 'builder' -ManagedSolution $null
        $Builder.createdIn = 'Microsoft Copilot Agent Builder'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Builder, (New-Agent 'ok'))
        Test-MPAIGOV1063 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'None of the 1 ' -and $Result -match 'Not judged.*builder' }
    }
}

Describe 'Test-MPAIGOV1064' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'skips as partial when a published agent''s environment is not listed (issue #130)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a'), (New-Agent 'lost' -EnvId 'gone'))
        Test-MPAIGOV1064 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'lost' }
    }
    It 'still fails and names the unlisted agent' {
        Set-Inventory -Environments @(New-Env 'e1' -Group '') -Agents @((New-Agent 'a'), (New-Agent 'lost' -EnvId 'gone'))
        Test-MPAIGOV1064 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Env e1' -and $Result -match 'lost' }
    }
    It 'ignores a draft in an unlisted environment' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'draft' -EnvId 'gone' -Published '')
        Test-MPAIGOV1064 | Should -Be $true
    }
    It 'fails for an environment with published agents and no group' {
        Set-Inventory -Environments @(New-Env 'e1' -Group '') -Agents @(New-Agent 'a')
        Test-MPAIGOV1064 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -cmatch '^Found 1 environment\(s\)' -and $Result -match 'Env e1' }
    }
    It 'passes when the environment is in a group' {
        Set-Inventory -Environments @(New-Env 'e1' -Group 'g1') -Agents @(New-Agent 'a')
        Test-MPAIGOV1064 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. Every environment that hosts a published Copilot Studio agent \(1 agent' }
    }
    It 'ignores an ungrouped environment with no published agents' {
        Set-Inventory -Environments @(New-Env 'e1' -Group '') -Agents @(New-Agent 'draft' -Published '')
        Test-MPAIGOV1064 | Should -Be $true
    }
}

Describe 'Test-MPAIGOV1065' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails Low when a published agent uses web search' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'web' -WebSearch $true), (New-Agent 'plain'))
        Test-MPAIGOV1065 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'web' }
    }
    It 'skips as partial when an agent has no web search value (issue #115)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'blank' -WebSearch $null), (New-Agent 'ok'))
        Test-MPAIGOV1065 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'blank' }
    }
    It 'passes when the agent with no web search value is approved' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'blank' -WebSearch $null)
        Test-MPAIGOV1065 -ApprovedAgentIds @('blank') | Should -Be $true
    }
    It 'ignores a draft with web search' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'draft' -Published '' -WebSearch $true)
        Test-MPAIGOV1065 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. None of the 0 published' }
    }
    It 'passes when no published agent uses web search' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a'), (New-Agent 'b'))
        Test-MPAIGOV1065 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. None of the 2 published Copilot Studio agent\(s\) checked use public web search' }
    }
    It 'passes when every web search agent is approved, ignoring case and spaces' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'web' -WebSearch $true)
        Test-MPAIGOV1065 -ApprovedAgentIds @(' WEB ') | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'AIGOV.ApprovedWebSearchAgents' }
    }
    It 'fails only for the agent that is not approved' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'ok' -WebSearch $true), (New-Agent 'other' -WebSearch $true))
        Test-MPAIGOV1065 -ApprovedAgentIds @('ok') | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '\| other \|' -and $Result -notmatch '\| ok \|' }
    }
    It 'skips when no environment is visible' {
        Set-Inventory -Environments @() -Agents @()
        Test-MPAIGOV1065 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't see the Power Platform inventory" }
    }
}

Describe 'Test-MPAIGOV1066' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Set-Inventory -Environments @(New-Env 'e1'), @(New-Env 'e2') -Agents @()
    }
    It 'passes when settings match the baseline' {
        Mock Get-AIGovCopilotSetting { @(@{ settingName = 'CopilotStudio_CUAEnabled'; displayName = 'Computer use'; value = $false }, @{ settingName = '__CrossGeoDataMovement__'; displayName = 'Geo'; value = $false }) }
        Test-MPAIGOV1066 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 2 baseline setting\(s\) match in 2 environment\(s\)\.' }
    }
    It 'fails for a setting that differs, naming the environment' {
        Mock Get-AIGovCopilotSetting { @(@{ settingName = 'CopilotStudio_CUAEnabled'; displayName = 'Computer use'; value = $true }, @{ settingName = '__CrossGeoDataMovement__'; displayName = 'Geo'; value = $false }) }
        Test-MPAIGOV1066 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'CopilotStudio_CUAEnabled' -and $Result -match 'True' }
    }
    It 'uses a custom baseline' {
        Mock Get-AIGovCopilotSetting { @(@{ settingName = 'CopilotStudio_CodeInterpreter'; displayName = 'Code'; value = $true }) }
        Test-MPAIGOV1066 -Baseline @('CopilotStudio_CodeInterpreter=true') | Should -Be $true
    }
    It 'skips instead of saying all settings match when a baseline setting is not returned (issue #91)' {
        Mock Get-AIGovCopilotSetting { @(@{ settingName = 'Other'; value = $true }) }
        Test-MPAIGOV1066 -Baseline @('Nope=false') | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'Not returned by the API'
        }
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $Result -match 'Well done' }
    }
    It 'still fails on a mismatch when another setting is not returned' {
        Mock Get-AIGovCopilotSetting { @(@{ settingName = 'CopilotStudio_CUAEnabled'; displayName = 'Computer use'; value = $true }) }
        Test-MPAIGOV1066 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Not returned by the API' }
    }
    It 'skips as partial when one environment cannot be read and the other matches' {
        Mock Get-AIGovCopilotSetting -ParameterFilter { $EnvironmentId -eq 'e1' } { @(@{ settingName = 'CopilotStudio_CUAEnabled'; displayName = 'Computer use'; value = $false }, @{ settingName = '__CrossGeoDataMovement__'; displayName = 'Geo'; value = $false }) }
        Mock Get-AIGovCopilotSetting -ParameterFilter { $EnvironmentId -ne 'e1' } { $null }
        Test-MPAIGOV1066 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match "Couldn't read the settings of 1 environment" }
    }
    It 'skips with an empty baseline' {
        Test-MPAIGOV1066 -Baseline @() | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Set AIGOV\.CopilotSettingBaseline' }
    }
    It 'treats baseline entries without a value as unset' {
        Test-MPAIGOV1066 -Baseline @('CopilotStudio_CUAEnabled', ' ') | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Set AIGOV\.CopilotSettingBaseline' }
        Should -Invoke Invoke-MtAzureResourceGraphRequest -Times 0
    }
    It 'skips when no environment can be read' {
        Mock Get-AIGovCopilotSetting { $null }
        Test-MPAIGOV1066 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read the Copilot governance settings of any environment" }
    }
    It 'treats a settings read that throws as unread' {
        Mock Get-AIGovCopilotSetting { throw '500 Internal Server Error' }
        Test-MPAIGOV1066 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read the Copilot governance settings of any environment" }
    }
}

Describe 'Test-MPAIGOV1067' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'passes when every agent identity is active' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { @{ id = 'i1'; accountEnabled = $true } }
        Test-MPAIGOV1067 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 published Copilot Studio agent\(s\) checked have an active Microsoft Entra agent identity\.$' }
    }
    It 'skips as partial when one identity cannot be read and the rest are active (issue #78)' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a' -Identity 'i1'), (New-Agent 'b' -Identity 'i2'))
        Mock Invoke-MtGraphRequest { throw 'unexpected lookup' }
        Mock Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'servicePrincipals/i1' } { @{ id = 'i1'; accountEnabled = $true } }
        Mock Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'servicePrincipals/i2' } { throw '503 Service Unavailable' }
        Test-MPAIGOV1067 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match "identity of 1 agent" }
    }
    It 'fails Low for an agent with no identity' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @((New-Agent 'a' -Identity ''), (New-Agent 'b'))
        Mock Invoke-MtGraphRequest { @{ id = 'i1'; accountEnabled = $true } }
        Test-MPAIGOV1067 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'No identity' }
    }
    It 'fails for a disabled or deleted identity' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { @{ id = 'i1'; accountEnabled = $false } }
        Test-MPAIGOV1067 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -cmatch '\| Disabled \|' }
        Mock Invoke-MtGraphRequest { throw 'Request_ResourceNotFound: 404' }
        Test-MPAIGOV1067 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -cmatch '\| Missing \|' }
    }
    It 'skips when no identity can be read' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a')
        Mock Invoke-MtGraphRequest { throw 'Forbidden 403' }
        Test-MPAIGOV1067 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read any agent identity in Microsoft Graph" }
    }
    It 'ignores drafts' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'draft' -Published '' -Identity '')
        Test-MPAIGOV1067 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'No published Copilot Studio agents were found.' }
    }
}

Describe 'US government clouds (1061-1067, issue #116)' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtGraphRequest { @{ id = 'x'; accountEnabled = $true } }
    }

    It 'skips <Name> as partial in GCC High when there are no findings' -ForEach @(
        @{ Name = '1061'; Run = { Test-MPAIGOV1061 } },
        @{ Name = '1062'; Run = { Test-MPAIGOV1062 } },
        @{ Name = '1063'; Run = { Test-MPAIGOV1063 } },
        @{ Name = '1064'; Run = { Test-MPAIGOV1064 } },
        @{ Name = '1065'; Run = { Test-MPAIGOV1065 } },
        @{ Name = '1067'; Run = { Test-MPAIGOV1067 } }
    ) {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a') -Cloud 'GCCHigh'
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'Agent Builder' }
    }

    It 'skips <Name> in DoD instead of saying there are no agents' -ForEach @(
        @{ Name = '1061'; Run = { Test-MPAIGOV1061 } },
        @{ Name = '1062'; Run = { Test-MPAIGOV1062 } },
        @{ Name = '1063'; Run = { Test-MPAIGOV1063 } },
        @{ Name = '1064'; Run = { Test-MPAIGOV1064 } },
        @{ Name = '1065'; Run = { Test-MPAIGOV1065 } },
        @{ Name = '1067'; Run = { Test-MPAIGOV1067 } }
    ) {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @() -Cloud 'DoD'
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'In DoD' }
    }

    It 'still fails in GCC High and names what was left out' {
        Set-Inventory -Environments @(New-Env 'e1') -Agents @(New-Agent 'a' -Owner '') -Cloud 'GCCHigh'
        Test-MPAIGOV1061 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No owner' -and $Result -match 'weren''t evaluated' }
    }
}

Describe 'Test-MPAIGOV1067 legacy and Agent Builder agents (issue #89)' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'reports an app-registration-only agent as a legacy identity to migrate' {
        $Legacy = New-Agent 'old' -Identity ''
        $Legacy.entraAppId = 'app1'
        $Legacy.createdIn = 'Copilot Studio'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Legacy)
        Test-MPAIGOV1067 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Legacy app registration - migrate' -and $Result -notmatch 'No identity' }
    }
    It 'does not judge Agent Builder agents, and names them' {
        $Built = New-Agent 'builder' -Identity ''
        $Built.createdIn = 'Microsoft Copilot Agent Builder'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Built, (New-Agent 'b'))
        Mock Invoke-MtGraphRequest { @{ id = 'i1'; accountEnabled = $true } }
        Test-MPAIGOV1067 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "Agent Builder agent\(s\) have no identity properties and weren't judged: builder" }
    }
    It 'passes and says so when only Agent Builder agents are published' {
        $Built = New-Agent 'builder' -Identity ''
        $Built.createdIn = 'Microsoft Copilot Agent Builder'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Built)
        Test-MPAIGOV1067 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^No published Copilot Studio agents with identity properties to check\.' -and $Result -match "weren't judged" }
    }
    It 'does not pass with only Agent Builder agents where the inventory has gaps (issue #116)' {
        $Built = New-Agent 'builder' -Identity ''
        $Built.createdIn = 'Microsoft Copilot Agent Builder'
        Set-Inventory -Environments @(New-Env 'e1') -Agents @($Built) -Cloud 'GCCHigh'
        Test-MPAIGOV1067 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'builder' }
    }
}

Describe 'Shared skip behavior (1061-1067)' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'skips <Name> when the inventory is not visible' -ForEach @(
        @{ Name = '1061'; Run = { Test-MPAIGOV1061 } }, @{ Name = '1062'; Run = { Test-MPAIGOV1062 } },
        @{ Name = '1063'; Run = { Test-MPAIGOV1063 } }, @{ Name = '1064'; Run = { Test-MPAIGOV1064 } },
        @{ Name = '1065'; Run = { Test-MPAIGOV1065 } }, @{ Name = '1066'; Run = { Test-MPAIGOV1066 } },
        @{ Name = '1067'; Run = { Test-MPAIGOV1067 } }
    ) {
        Set-Inventory -Environments @() -Agents @()
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't see the Power Platform inventory" }
    }

    It 'skips <Name> when Resource Graph fails' -ForEach @(
        @{ Name = '1061'; Run = { Test-MPAIGOV1061 } }, @{ Name = '1062'; Run = { Test-MPAIGOV1062 } },
        @{ Name = '1063'; Run = { Test-MPAIGOV1063 } }, @{ Name = '1064'; Run = { Test-MPAIGOV1064 } },
        @{ Name = '1065'; Run = { Test-MPAIGOV1065 } }, @{ Name = '1066'; Run = { Test-MPAIGOV1066 } },
        @{ Name = '1067'; Run = { Test-MPAIGOV1067 } }
    ) {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        & $Run | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't query Azure Resource Graph for the Power Platform inventory" -and $null -ne $SkippedError
        }
    }
}
