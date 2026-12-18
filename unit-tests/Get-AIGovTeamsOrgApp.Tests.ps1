BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovTeamsOrgApp.ps1"

    function New-Def([string]$State = 'published', $Bot = $null, [object[]]$Rsc = @()) {
        @{ id = 'd'; version = '1.0.0'; publishingState = $State; bot = $Bot; createdBy = $null; lastModifiedDateTime = $null
           authorization = @{ requiredPermissionSet = @{ resourceSpecificPermissions = $Rsc } } }
    }
    function Set-Catalog([object[]]$Apps) { $script:Catalog = $Apps; Mock Invoke-MtGraphRequest { $script:Catalog } }
}

Describe 'Get-AIGovTeamsOrgApp' {
    It 'returns one row per published definition with the creator and last change, and none for an app with no published definition' {
        $Def = New-Def -Rsc @(@{ permissionValue = 'X'; permissionType = 'delegated' })
        $Def.createdBy = @{ user = @{ id = 'u1' } }
        $Def.lastModifiedDateTime = '2026-12-01T00:00:00Z'
        Set-Catalog @(
            @{ id = 'a1'; displayName = 'Two'; appDefinitions = @($Def, (New-Def)) }
            @{ id = 'a2'; displayName = 'Draft'; appDefinitions = @((New-Def -State 'submitted')) }
            @{ id = 'a3'; displayName = 'Empty'; appDefinitions = @() }
        )
        $Rows = @(Get-AIGovTeamsOrgApp)
        $Rows.Count | Should -Be 2
        @($Rows.AppId | Sort-Object -Unique) | Should -Be @('a1')
        $Rows[0].CreatedBy | Should -BeExactly 'u1'
        $Rows[0].LastModified | Should -BeExactly '2026-12-01T00:00:00Z'
        $Rows[0].HasBot | Should -Be $false
        $Rows[0].BotId | Should -BeExactly ''
        @($Rows[0].ApplicationPermission).Count | Should -Be 0
    }
    It 'lets a catalog read error reach the caller' {
        Mock Invoke-MtGraphRequest { throw 'Forbidden 403' }
        { Get-AIGovTeamsOrgApp } | Should -Throw '*Forbidden 403*'
    }
}
