function Test-MPAIGOV1090 {
    <#
    .SYNOPSIS
    Finds pay-as-you-go Copilot and Power Platform billing with no Azure budget that alerts someone.
    .DESCRIPTION
    Pay-as-you-go usage is billed to a Microsoft.PowerPlatform/accounts resource in an Azure subscription and
    resource group. Microsoft's guidance is to put an Azure Cost Management budget with alerts on it. This check
    collects those billing targets from two places:
      - Enabled Microsoft 365 Copilot spending policies whose billingMethods include payAsYouGo (Graph beta
        copilot/costManagement/spendingPolicies, property billingInstrument).
      - Enabled Power Platform billing policies (Power Platform API licensing/billingPolicies, api-version
        2024-10-01, property billingInstrument), which bill Copilot Studio and other Power Platform meters.
    For each subscription and resource group it reads Microsoft.Consumption/budgets at the resource group and at
    the subscription. A subscription budget whose filter restricts it (dimensions, tags or an and expression)
    isn't counted, because the filter may leave the resource group out. An empty filter, which the API returns
    as "filter": {} for a subscription-wide budget, restricts nothing, so that budget counts. A target is
    reported when no budget covers it, or when no covering budget has an enabled alert with a recipient (an
    email address, action group or role).

    A spending policy marked pay-as-you-go with no billing target recorded is listed as unread. Budgets don't stop
    spending: they only alert. A source or scope that can't be read is listed, and a clean result then skips as
    partial. Never passes on data it couldn't read.
    .EXAMPLE
    Test-MPAIGOV1090
    .LINK
    https://learn.microsoft.com/power-platform/admin/manage-usage-microsoft-copilot-harness
    .LINK
    https://learn.microsoft.com/azure/cost-management-billing/costs/tutorial-acm-create-budgets
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1090',
        Title        = 'Pay-as-you-go Copilot billing should have an Azure budget with alerts',
        Product      = 'azure',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'AzureResource',
        Severity     = 'Medium',
        Service      = ('Graph', 'Azure'),
        Permission   = ('Graph:Scope:CopilotCostManagement-Policy.Read.All', 'PowerPlatform:Delegated:Licensing.BillingPolicies.Read | Graph:Role:Power Platform Administrator', 'Azure:Role:Cost Management Reader | Azure:Role:Reader'),
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $Targets = @{}
    $Unread = [System.Collections.Generic.List[string]]::new()
    $SourcesRead = 0
    $AddTarget = {
        param([string]$Sub, [string]$Rg, [string]$Source)
        $Key = "$Sub/$Rg".ToLowerInvariant()
        if (-not $Targets.ContainsKey($Key)) {
            $Targets[$Key] = [pscustomobject]@{ Subscription = $Sub; ResourceGroup = $Rg; Sources = [System.Collections.Generic.List[string]]::new() }
        }
        $Targets[$Key].Sources.Add($Source)
    }

    # 1. Microsoft 365 Copilot spending policies funded by pay-as-you-go.
    try {
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status', 'billingMethods', 'billingInstrument')
        )
        $SourcesRead++
        foreach ($Policy in @($Policies | Where-Object { [string]$_.status -eq 'enabled' -and (@($_.billingMethods) -join ',') -match '(?i)payAsYouGo' })) {
            $Instrument = $Policy.billingInstrument
            if ($Instrument -and $Instrument.billingSubscriptionId -and $Instrument.billingResourceGroup) {
                & $AddTarget ([string]$Instrument.billingSubscriptionId) ([string]$Instrument.billingResourceGroup) "Spending policy: $($Policy.displayName)"
            } else {
                $Unread.Add("spending policy $($Policy.displayName) (pay-as-you-go, but no billing target was returned)")
            }
        }
    } catch {
        Write-Verbose "Couldn't read spending policies: $($_.Exception.Message)"
        $Unread.Add('Microsoft 365 Copilot spending policies (needs CopilotCostManagement-Policy.Read.All)')
    }

    # 2. Power Platform pay-as-you-go billing policies.
    try {
        $BillingPolicies = Invoke-AIGovPowerPlatformGet -Path 'licensing/billingPolicies?api-version=2024-10-01'
    } catch {
        Write-Verbose "Couldn't read Power Platform billing policies: $($_.Exception.Message)"
        $BillingPolicies = $null
    }
    if ($null -eq $BillingPolicies) {
        $Unread.Add('Power Platform billing policies (needs the Power Platform administrator role, or Licensing.BillingPolicies.Read)')
    } else {
        $SourcesRead++
        foreach ($Plan in @($BillingPolicies | Where-Object { [string]$_.status -eq 'Enabled' })) {
            $Instrument = $Plan.billingInstrument
            if ($Instrument -and $Instrument.subscriptionId -and $Instrument.resourceGroup) {
                & $AddTarget ([string]$Instrument.subscriptionId) ([string]$Instrument.resourceGroup) "Power Platform billing policy: $($Plan.name)"
            } else {
                $Unread.Add("Power Platform billing policy $($Plan.name) (no billing target was returned)")
            }
        }
    }

    if ($SourcesRead -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
            "Couldn't read pay-as-you-go billing from either source: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
        )
        return $null
    }

    # 3. Budgets at each resource group and subscription.
    # A budget filter restricts coverage only when it holds a value: a dimension, a tag or an `and` expression
    # (https://learn.microsoft.com/rest/api/consumption/budgets/list). The API returns "filter": {} for a
    # subscription-wide budget, and null, empty strings, empty lists and empty objects restrict nothing.
    $HasFilterValue = $null
    $HasFilterValue = {
        param($Value)
        if ($null -eq $Value) { return $false }
        if ($Value -is [string]) { return -not [string]::IsNullOrWhiteSpace($Value) }
        if ($Value -is [System.Collections.IDictionary]) { return @($Value.Values | Where-Object { & $HasFilterValue $_ }).Count -gt 0 }
        if ($Value -is [System.Management.Automation.PSCustomObject]) { return @($Value.PSObject.Properties | Where-Object { & $HasFilterValue $_.Value }).Count -gt 0 }
        if ($Value -is [System.Collections.IEnumerable]) { return @($Value | Where-Object { & $HasFilterValue $_ }).Count -gt 0 }
        return $true
    }
    $SubscriptionBudgets = @{}
    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $Covered = 0
    foreach ($Target in $Targets.Values) {
        $Sub = $Target.Subscription
        $Budgets = @()
        $Read = $true
        try {
            $RgBudgets = Invoke-AIGovAzureList -RelativeUri "/subscriptions/$Sub/resourceGroups/$($Target.ResourceGroup)/providers/Microsoft.Consumption/budgets" -ApiVersion '2023-05-01'
            if ($null -eq $RgBudgets) { $Read = $false } else { $Budgets += @($RgBudgets) }
            if (-not $SubscriptionBudgets.ContainsKey($Sub)) {
                $SubscriptionBudgets[$Sub] = Invoke-AIGovAzureList -RelativeUri "/subscriptions/$Sub/providers/Microsoft.Consumption/budgets" -ApiVersion '2023-05-01'
            }
            if ($null -eq $SubscriptionBudgets[$Sub]) { $Read = $false } else { $Budgets += @($SubscriptionBudgets[$Sub] | Where-Object { -not (& $HasFilterValue $_.properties.filter) }) }
        } catch {
            Write-Verbose "Couldn't read budgets for $Sub/$($Target.ResourceGroup): $($_.Exception.Message)"
            $Read = $false
        }

        $Alerting = @(
            foreach ($Budget in $Budgets) {
                $Notifications = $Budget.properties.notifications
                if ($null -eq $Notifications) { continue }
                $Entries = if ($Notifications -is [System.Collections.IDictionary]) { @($Notifications.Values) } else { @($Notifications.PSObject.Properties | ForEach-Object Value) }
                $Live = @($Entries | Where-Object {
                        $_.enabled -ne $false -and
                        @(@($_.contactEmails) + @($_.contactGroups) + @($_.contactRoles) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0
                    })
                if ($Live.Count -gt 0) { $Budget }
            }
        )

        if ($Alerting.Count -gt 0) { $Covered++; continue }
        if (-not $Read) {
            $Unread.Add("budgets for subscription $Sub, resource group $($Target.ResourceGroup) (needs Reader or Cost Management Reader)")
            continue
        }
        $Findings.Add([pscustomobject]@{
                Subscription  = $Sub
                ResourceGroup = $Target.ResourceGroup
                Billing       = ($Target.Sources | Sort-Object -Unique) -join '; '
                Issue         = if ($Budgets.Count -eq 0) { 'No Azure budget on the resource group or its subscription' } else { 'An Azure budget exists, but none sends an alert to anyone' }
            })
    }

    $UnreadText = if ($Unread.Count -gt 0) { "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')." } else { '' }

    if ($Findings.Count -eq 0) {
        if ($Unread.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: $Covered pay-as-you-go billing target(s) have an Azure budget with alerts, but not everything could be read.$UnreadText"
            return $null
        }
        if ($Targets.Count -eq 0) {
            Add-MtTestResultDetail -Result 'Well done. No enabled pay-as-you-go Copilot or Power Platform billing was found, so no Azure budget is needed.'
        } else {
            Add-MtTestResultDetail -Result "Well done. All $Covered pay-as-you-go billing target(s) have an Azure budget that sends alerts."
        }
        return $true
    }

    $Result = "Found $($Findings.Count) of $($Targets.Count) pay-as-you-go billing target(s) with no Azure budget that alerts anyone. Budgets don't stop spending, but without one nobody hears about it until the invoice.$UnreadText"
    $Result += "`n`n| Subscription | Resource group | Billed by | Issue |`n| --- | --- | --- | --- |"
    foreach ($Item in ($Findings | Sort-Object Subscription, ResourceGroup)) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Subscription) | $(ConvertTo-AIGovMarkdownCell -Text $Item.ResourceGroup) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Billing) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Issue) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
