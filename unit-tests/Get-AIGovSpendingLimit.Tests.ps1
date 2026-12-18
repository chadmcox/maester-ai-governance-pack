BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingLimit.ps1"

    function New-Limited($Value, $Unit) {
        [pscustomobject]@{ '@odata.type' = '#microsoft.graph.limitedCostManagementQuantity'; value = $Value; unit = $Unit }
    }
}

Describe 'Get-AIGovSpendingLimit' {
    It 'reports a missing limit as not set and unknown' {
        $Limit = Get-AIGovSpendingLimit -Limit $null
        $Limit.Known | Should -Be $false
        $Limit.Unlimited | Should -Be $false
        $Limit.Value | Should -BeNullOrEmpty
        $Limit.Text | Should -BeExactly '(not set)'
    }

    It 'reports an unlimited quantity as known and unlimited' {
        $Limit = Get-AIGovSpendingLimit -Limit ([pscustomobject]@{ '@odata.type' = '#microsoft.graph.unlimitedCostManagementQuantity' })
        $Limit.Known | Should -Be $true
        $Limit.Unlimited | Should -Be $true
        $Limit.Value | Should -BeNullOrEmpty
        $Limit.Text | Should -BeExactly 'Unlimited'
    }

    It 'reads a number and its unit, in the invariant culture' {
        $Limit = Get-AIGovSpendingLimit -Limit (New-Limited '12.5' 'copilotCredit')
        $Limit.Known | Should -Be $true
        $Limit.Unlimited | Should -Be $false
        $Limit.Value | Should -Be 12.5
        $Limit.Unit | Should -BeExactly 'copilotCredit'
        $Limit.Text | Should -BeExactly '12.5 copilotCredit'
    }

    It 'reads a numeric value with no unit, and trims the text' {
        $Limit = Get-AIGovSpendingLimit -Limit (New-Limited 5000 $null)
        $Limit.Known | Should -Be $true
        $Limit.Value | Should -Be 5000
        $Limit.Text | Should -BeExactly '5000'
    }

    It 'reports a limit whose value is <Case> as unreadable, not as zero' -ForEach @(
        @{ Case = 'missing'; Value = $null }
        @{ Case = 'not a number'; Value = 'lots' }
    ) {
        $Limit = Get-AIGovSpendingLimit -Limit (New-Limited $Value 'copilotCredit')
        $Limit.Known | Should -Be $false
        $Limit.Unlimited | Should -Be $false
        $Limit.Value | Should -BeNullOrEmpty
        $Limit.Text | Should -BeExactly '(unreadable)'
    }
}
