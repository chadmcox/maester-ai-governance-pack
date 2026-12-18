# Dev-only Pester unit tests for Add-AIGovSpendingAudiencePolicy (issue #60). Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingLimit.ps1"
    . "$PSScriptRoot/../pack/helpers/Add-AIGovSpendingAudiencePolicy.ps1"

    function New-Capped([object]$PerUser, [object]$Period) {
        $Policy = New-AIGovPolicy -Id 'p1' -Name 'Pilot' -PerUser $PerUser
        $Policy.periodLimit = if ([string]$Period -eq 'none') { $null } else { New-AIGovLimit $Period }
        $Policy | Add-Member -NotePropertyName createdDateTime -NotePropertyValue '2026-11-01T00:00:00Z' -PassThru
    }
}

Describe 'Add-AIGovSpendingAudiencePolicy' {
    It 'creates the audience once and adds each policy to it' {
        $Audiences = @{}
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'g1' -DisplayName 'Pilot users' -Policy (New-Capped 500 1000) -Services 'cowork' -IsGroupScoped
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'g1' -DisplayName 'Renamed' -Policy (New-AIGovPolicy -Id 'p2' -Name 'Second' -PerUser 200) -Services 'cowork', 'chat'
        $Audiences.Keys | Should -Be @('g1')
        $Audiences['g1'].DisplayName | Should -BeExactly 'Pilot users'
        $Audiences['g1'].Policies.Id | Should -Be @('p1', 'p2')
        $Audiences['g1'].Policies[0].IsGroupScoped | Should -BeTrue
        $Audiences['g1'].Policies[1].IsGroupScoped | Should -BeFalse
        $Audiences['g1'].Policies[1].Services | Should -Be @('cowork', 'chat')
        $Audiences['g1'].Policies[0].Created | Should -BeExactly '2026-11-01T00:00:00Z'
    }

    It 'compares by the per-user limit when there is one' {
        $Audiences = @{}
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'g1' -Policy (New-Capped 500 1000)
        $Effective = $Audiences['g1'].Policies[0].Effective
        $Effective.Value | Should -Be 500
        $Effective.Text | Should -BeExactly '500 credits'
        $Audiences['g1'].Policies[0].Period.Value | Should -Be 1000
    }

    It 'falls back to the policy limit, and says so, when there is no per-user limit' {
        $Audiences = @{}
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'All users' -Policy (New-Capped 'unlimited' 1000)
        $Effective = $Audiences['All users'].Policies[0].Effective
        $Effective.Known | Should -BeTrue
        $Effective.Unlimited | Should -BeFalse
        $Effective.Value | Should -Be 1000
        $Effective.Text | Should -BeExactly "1000 credits, the policy limit, as there's no per-user limit"
    }

    It 'is unlimited when neither the per-user nor the policy limit caps spend' {
        $Audiences = @{}
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'g1' -Policy (New-Capped 'unlimited' 'unlimited')
        $Effective = $Audiences['g1'].Policies[0].Effective
        $Effective.Known | Should -BeTrue
        $Effective.Unlimited | Should -BeTrue
        $Effective.Text | Should -BeExactly 'Unlimited'
    }

    It 'is unknown when there is no per-user limit and the policy limit is missing' {
        $Audiences = @{}
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'g1' -Policy (New-Capped 'unlimited' 'none')
        $Audiences['g1'].Policies[0].Effective.Known | Should -BeFalse
        $Audiences['g1'].Policies[0].Effective.Text | Should -BeExactly '(not set)'
    }

    It 'is unknown when the per-user limit is missing' {
        $Audiences = @{}
        $Policy = New-Capped 500 1000
        $Policy.perUserLimit = $null
        Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key 'g1' -Policy $Policy
        $Audiences['g1'].Policies[0].Effective.Known | Should -BeFalse
    }
}
