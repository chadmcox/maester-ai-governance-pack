# Dev-only Pester unit tests for Get-AIGovCopilotLicenseState (issue #60). More cases are in
# Test.MP.AIGOV.Helpers.Tests.ps1. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotLicenseState.ps1"

    function New-User([object[]]$Licenses, [object[]]$States) {
        [pscustomobject]@{ assignedLicenses = $Licenses; licenseAssignmentStates = $States }
    }
    function New-License([string]$Sku = 'sku', [string[]]$Disabled = @()) { [pscustomobject]@{ skuId = $Sku; disabledPlans = $Disabled } }
    function New-State([string]$Sku = 'sku', [string]$State = 'Active') { [pscustomobject]@{ skuId = $Sku; state = $State } }
}

Describe 'Get-AIGovCopilotLicenseState' {
    It 'returns Working when the license has no assignment state entry' {
        Get-AIGovCopilotLicenseState -User (New-User @(New-License) @()) -CopilotSkuIds 'sku' -CopilotServicePlanIds 'plan' | Should -BeExactly 'Working'
    }

    It 'returns Error when the only state of the Copilot SKU is <State>' -ForEach @(
        @{ State = 'Disabled' }
        @{ State = 'Error' }
        @{ State = '' }
    ) {
        Get-AIGovCopilotLicenseState -User (New-User @(New-License) @(New-State -State $State)) -CopilotSkuIds 'sku' -CopilotServicePlanIds 'plan' |
            Should -BeExactly 'Error'
    }

    It 'ignores the state of a SKU that has no Copilot plan' {
        $User = New-User @((New-License), (New-License 'e5')) @(New-State 'e5' 'Error')
        Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds 'sku' -CopilotServicePlanIds 'plan' | Should -BeExactly 'Working'
    }

    It 'returns Working when one of two Copilot licenses has the plan on' {
        $User = New-User @((New-License 'a' -Disabled 'plan'), (New-License 'b')) @((New-State 'a'), (New-State 'b'))
        Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds 'a', 'b' -CopilotServicePlanIds 'plan' | Should -BeExactly 'Working'
    }

    It 'counts only the plans the SKU contains, when SkuPlanIds is given' {
        $User = New-User @(New-License -Disabled 'planB') @()
        Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds 'sku' -CopilotServicePlanIds 'planA', 'planB' -SkuPlanIds @{ sku = @('planA', 'planB') } | Should -BeExactly 'Working'
        Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds 'sku' -CopilotServicePlanIds 'planA', 'planB' -SkuPlanIds @{ sku = @('planB') } | Should -BeExactly 'Turned off'
    }

    It 'returns None for a user with no Copilot SKU IDs to match, or only empty license entries' {
        Get-AIGovCopilotLicenseState -User (New-User @(New-License) @()) -CopilotSkuIds @() -CopilotServicePlanIds 'plan' | Should -BeExactly 'None'
        Get-AIGovCopilotLicenseState -User (New-User @($null) @()) -CopilotSkuIds 'sku' -CopilotServicePlanIds 'plan' | Should -BeExactly 'None'
    }
}
