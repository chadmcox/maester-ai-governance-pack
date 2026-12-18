# Regression tests for issue #161: a subscription-wide budget returned with "filter": {} must count as covering
# the billing resource group, while a filter that restricts the budget must still be left out.
BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovPowerPlatformGet.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1090.ps1"

    function New-FilterPolicy {
        [pscustomobject]@{ id = 'P1'; displayName = 'P1'; status = 'enabled'; billingMethods = 'payAsYouGo'
            billingInstrument = [pscustomobject]@{ billingSubscriptionId = 's1'; billingResourceGroup = 'rg1' } }
    }
    function New-FilterBudget($Filter, [switch]$ActionGroupOnly) {
        $Entry = if ($ActionGroupOnly) {
            [pscustomobject]@{ enabled = $true; contactEmails = @(); contactGroups = @('/subscriptions/s1/resourceGroups/ops/providers/microsoft.insights/actionGroups/finops'); contactRoles = @() }
        } else {
            [pscustomobject]@{ enabled = $true; contactEmails = @('finops@x.com'); contactGroups = @(); contactRoles = @() }
        }
        [pscustomobject]@{ name = 'monthly'; properties = [pscustomobject]@{ amount = 100; timeGrain = 'Monthly'; notifications = [pscustomobject]@{ actual80 = $Entry }; filter = $Filter } }
    }
    function Set-SubscriptionBudget($Budget) {
        $script:SubscriptionBudget = $Budget
        Mock Invoke-MtAzureRequest {
            if ($RelativeUri -match 'resourceGroups/rg1/') { return [pscustomobject]@{ value = @() } }
            if ($RelativeUri -match 's1/providers/Microsoft.Consumption/budgets') { return [pscustomobject]@{ value = @($script:SubscriptionBudget) } }
            throw "Unexpected RelativeUri in test: $RelativeUri"
        }
    }
}

Describe 'Test-MPAIGOV1090 budget filters (issue #161)' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-AIGovPowerPlatformGet { , @() }
        Mock Invoke-MtGraphRequest { @(New-FilterPolicy) }
    }
    It 'counts a subscription budget whose filter is an empty object' {
        Set-SubscriptionBudget (New-FilterBudget -Filter ([pscustomobject]@{}) -ActionGroupOnly)
        Test-MPAIGOV1090 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'All 1 pay-as-you-go billing target' }
    }
    It 'counts a subscription budget whose filter is an empty hashtable' {
        Set-SubscriptionBudget (New-FilterBudget -Filter @{})
        Test-MPAIGOV1090 | Should -Be $true
    }
    It 'counts a filter whose members are all null or empty' {
        Set-SubscriptionBudget (New-FilterBudget -Filter ([pscustomobject]@{ and = @(); dimensions = $null; tags = [pscustomobject]@{} }))
        Test-MPAIGOV1090 | Should -Be $true
    }
    It 'still leaves out a subscription budget whose filter has a dimension' {
        $Filter = [pscustomobject]@{ dimensions = [pscustomobject]@{ name = 'ResourceGroupName'; operator = 'In'; values = @('other-rg') } }
        Set-SubscriptionBudget (New-FilterBudget -Filter $Filter)
        Test-MPAIGOV1090 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'No Azure budget on the resource group or its subscription' }
    }
    It 'still leaves out a subscription budget whose filter has a tag or an and expression' {
        Set-SubscriptionBudget (New-FilterBudget -Filter ([pscustomobject]@{ tags = [pscustomobject]@{ name = 'costCenter'; operator = 'In'; values = @('42') } }))
        Test-MPAIGOV1090 | Should -Be $false
        $And = [pscustomobject]@{ and = @([pscustomobject]@{ dimensions = [pscustomobject]@{ name = 'ResourceId'; operator = 'In'; values = @('/x') } }) }
        Set-SubscriptionBudget (New-FilterBudget -Filter $And)
        Test-MPAIGOV1090 | Should -Be $false
    }
}
