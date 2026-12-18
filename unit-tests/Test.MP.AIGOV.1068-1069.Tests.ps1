BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovTeamsOrgApp.ps1"
    foreach ($Id in 1068..1069) { . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.$Id.ps1" }

    function New-Def([string]$State = 'published', $Bot = $null, [object[]]$Rsc = @()) {
        @{ id = 'd'; version = '1.0.0'; publishingState = $State; bot = $Bot; createdBy = $null; lastModifiedDateTime = $null
           authorization = @{ requiredPermissionSet = @{ resourceSpecificPermissions = $Rsc } } }
    }
    function Set-Catalog([object[]]$Apps) { $script:Catalog = $Apps; Mock Invoke-MtGraphRequest { $script:Catalog } }
}

Describe 'Get-AIGovTeamsOrgApp' {
    It 'returns only published definitions and flattens bot and permissions' {
        Set-Catalog @(@{ id = 'a1'; displayName = 'One'; appDefinitions = @((New-Def -State 'submitted'), (New-Def -Bot @{ id = 'b1' } -Rsc @(@{ permissionValue = 'Chat.Manage.Chat'; permissionType = 'application' }, @{ permissionValue = 'X'; permissionType = 'delegated' }))) })
        $Rows = @(Get-AIGovTeamsOrgApp)
        $Rows.Count | Should -Be 1
        $Rows[0].HasBot | Should -Be $true
        $Rows[0].BotId | Should -Be 'b1'
        @($Rows[0].ApplicationPermission) | Should -Be @('Chat.Manage.Chat')
    }
    It 'requests the organization catalog with appDefinitions expanded' {
        Set-Catalog @()
        $null = Get-AIGovTeamsOrgApp
        Should -Invoke Invoke-MtGraphRequest -Times 1 -ParameterFilter { $RelativeUri -eq 'appCatalogs/teamsApps' -and $QueryParameters['$filter'] -eq "distributionMethod eq 'organization'" -and $QueryParameters['$expand'] -match '^appDefinitions\(\$expand=bot;\$select=.+,bot\)$' }
    }
}

Describe 'Test-MPAIGOV1068' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails Low and lists apps with a bot' {
        Set-Catalog @(@{ id = 'a1'; displayName = 'Botty'; appDefinitions = @(New-Def -Bot @{ id = 'b1' }) }, @{ id = 'a2'; displayName = 'Plain'; appDefinitions = @(New-Def) })
        Test-MPAIGOV1068 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Botty' -and $Result -notmatch 'Plain' }
    }
    It 'passes when no app has a bot' {
        Set-Catalog @(@{ id = 'a2'; displayName = 'Plain'; appDefinitions = @(New-Def) })
        Test-MPAIGOV1068 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. None of the 1 published app\(s\) in the organization catalog contain a bot\.' }
    }
    It 'ignores a bot that is not published' {
        Set-Catalog @(@{ id = 'a1'; displayName = 'Botty'; appDefinitions = @(New-Def -State 'rejected' -Bot @{ id = 'b1' }) })
        Test-MPAIGOV1068 | Should -Be $true
    }
    It 'skips when the catalog cannot be read' {
        Mock Invoke-MtGraphRequest { throw 'Forbidden 403' }
        Test-MPAIGOV1068 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read the Teams app catalog, which needs AppCatalog\.Read\.All\. Error: Forbidden 403$" }
    }
}

Describe 'Test-MPAIGOV1069' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'fails Medium for an application RSC permission' {
        Set-Catalog @(@{ id = 'a1'; displayName = 'Risky'; appDefinitions = @(New-Def -Rsc @(@{ permissionValue = 'Channel.Delete.Group'; permissionType = 'application' })) })
        Test-MPAIGOV1069 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Channel.Delete.Group' }
    }
    It 'passes for delegated-only permissions' {
        Set-Catalog @(@{ id = 'a1'; displayName = 'Fine'; appDefinitions = @(New-Def -Rsc @(@{ permissionValue = 'ChannelMeeting.ReadBasic.Group'; permissionType = 'delegated' })) })
        Test-MPAIGOV1069 | Should -Be $true
    }
    It 'passes for an empty catalog' {
        Set-Catalog @()
        Test-MPAIGOV1069 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. None of the 0 published app\(s\) in the organization catalog request application resource-specific permissions\.' }
    }
    It 'skips when the catalog cannot be read' {
        Mock Invoke-MtGraphRequest { throw '{"error":{"code":"BadRequest","message":"Parsing failed."}}' }
        Test-MPAIGOV1069 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read the Teams app catalog" -and $SkippedCustomReason -cmatch 'Error: Parsing failed\.$' }
    }
}
