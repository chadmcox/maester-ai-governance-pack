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

    The spending policy rule applies to any policy type. A policy whose @odata.type the API doesn't document
    (possibly a Copilot Studio resource-based policy) and that returns no status or billing method is listed as
    not judged. Copilot Studio spending can be managed in the Microsoft 365 admin center with a resource-based
    spending policy; for the environments it covers, linked Power Platform billing plans no longer apply. When
    AIGOV.M365ManagedSpendingEnvironments is set, the check reads the environments linked to each Power Platform
    billing policy, and a billing policy whose linked environments are all in the setting is left out and
    listed. The single value '*' means an All environments policy exists: Power Platform billing policies aren't
    read, and a clean result skips instead of passing. A policy of an undocumented type is named as a possible
    resource-based policy next to Power Platform findings.
    .PARAMETER M365ManagedEnvironments
    Environment IDs or display names whose Copilot Studio spending a Microsoft 365 resource-based spending
    policy manages. '*' means every environment.
    .EXAMPLE
    Test-MPAIGOV1090
    .LINK
    https://learn.microsoft.com/power-platform/admin/manage-usage-microsoft-copilot-harness
    .LINK
    https://learn.microsoft.com/azure/cost-management-billing/costs/tutorial-acm-create-budgets
    .LINK
    https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs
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
    param(
        [MaesterParameter(Setting = 'AIGOV.M365ManagedSpendingEnvironments')]
        [string[]] $M365ManagedEnvironments = @()
    )

    $M365ManagedEnvironments = @($M365ManagedEnvironments | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $AllManaged = $M365ManagedEnvironments -contains '*'
    $Targets = @{}
    $Unread = [System.Collections.Generic.List[string]]::new()
    $NotJudged = [System.Collections.Generic.List[string]]::new()
    $Possible = [System.Collections.Generic.List[string]]::new()
    $ManagedPlans = [System.Collections.Generic.List[string]]::new()
    $Notes = [System.Collections.Generic.List[string]]::new()
    $PolicyListRead = $false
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
        $PolicyListRead = $true
        $Judged = foreach ($Policy in @($Policies | Where-Object { $_ })) {
            $Kind = Get-AIGovSpendingPolicyKind -Policy $Policy
            if ($Kind.Kind -eq 'Other' -and [string]$Policy.status -ne 'disabled') {
                $Possible.Add("$(if ($Policy.displayName) { [string]$Policy.displayName } else { [string]$Policy.id }) ($($Kind.Type))")
            }
            if (-not $Kind.Documented -and ([string]::IsNullOrWhiteSpace([string]$Policy.status) -or $null -eq $Policy.billingMethods)) {
                $NotJudged.Add($Kind.Label)
                continue
            }
            $Policy
        }
        foreach ($Policy in @($Judged | Where-Object { [string]$_.status -eq 'enabled' -and (@($_.billingMethods) -join ',') -match '(?i)payAsYouGo' })) {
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

    # 2. Power Platform pay-as-you-go billing policies. Linked billing plans don't apply to environments that a
    # Microsoft 365 resource-based spending policy covers.
    if ($AllManaged) {
        $Notes.Add("AIGOV.M365ManagedSpendingEnvironments is '*': a Microsoft 365 resource-based spending policy covers all environments, so linked Power Platform billing policies don't apply to Copilot Studio and weren't read or judged. Confirm in the Microsoft 365 admin center that the policy has a monthly limit, a per-agent limit and alerts.")
    } else {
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
            # Environment names in the setting are matched through the Power Platform inventory, when it can be read.
            # Environment IDs are GUIDs (the default environment is Default-<tenant ID>); anything else may be a name.
            $EnvironmentNames = @{}
            $HasNames = @($M365ManagedEnvironments | Where-Object { $_ -notmatch '^(?i)(default-)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' }).Count -gt 0
            if ($HasNames) {
                try {
                    foreach ($Environment in @((Get-AIGovCopilotStudioAgent).Environments)) {
                        if ($Environment.environmentId) { $EnvironmentNames[([string]$Environment.environmentId).ToLowerInvariant()] = [string]$Environment.environmentName }
                    }
                } catch {
                    Write-Verbose "Couldn't read the Power Platform inventory: $($_.Exception.Message)"
                }
                if ($EnvironmentNames.Count -eq 0) {
                    $Notes.Add('Environment names in AIGOV.M365ManagedSpendingEnvironments couldn''t be resolved because the Power Platform inventory couldn''t be read, so only environment IDs were matched.')
                }
            }
            foreach ($Plan in @($BillingPolicies | Where-Object { [string]$_.status -eq 'Enabled' })) {
                if ($M365ManagedEnvironments.Count -gt 0) {
                    $Linked = $null
                    try {
                        $Linked = Invoke-AIGovPowerPlatformGet -Path "licensing/billingPolicies/$($Plan.id)/environments?api-version=2024-10-01"
                    } catch {
                        Write-Verbose "Couldn't read the environments of billing policy $($Plan.name): $($_.Exception.Message)"
                    }
                    if ($null -eq $Linked) {
                        $Notes.Add("The environments linked to Power Platform billing policy $($Plan.name) couldn't be read, so it was judged as before.")
                    } else {
                        $Ids = @($Linked | ForEach-Object { ([string]$_.environmentId).ToLowerInvariant() } | Where-Object { $_ } | Sort-Object -Unique)
                        $Covered = @($Ids | Where-Object {
                                (Test-AIGovApproved -Value $_ -Approved $M365ManagedEnvironments) -or
                                ($EnvironmentNames.ContainsKey($_) -and (Test-AIGovApproved -Value $EnvironmentNames[$_] -Approved $M365ManagedEnvironments))
                            })
                        if ($Ids.Count -gt 0 -and $Covered.Count -eq $Ids.Count) {
                            $ManagedPlans.Add("$($Plan.name) ($($Ids.Count) environment(s))")
                            continue
                        }
                        if ($Covered.Count -gt 0) {
                            $Notes.Add("Power Platform billing policy $($Plan.name): $($Covered.Count) of $($Ids.Count) linked environment(s) are managed in the Microsoft 365 admin center; it still bills the others, so it was judged.")
                        }
                    }
                }
                $Instrument = $Plan.billingInstrument
                if ($Instrument -and $Instrument.subscriptionId -and $Instrument.resourceGroup) {
                    & $AddTarget ([string]$Instrument.subscriptionId) ([string]$Instrument.resourceGroup) "Power Platform billing policy: $($Plan.name)"
                } else {
                    $Unread.Add("Power Platform billing policy $($Plan.name) (no billing target was returned)")
                }
            }
        }
    }
    if ($ManagedPlans.Count -gt 0) {
        $Notes.Add("$($ManagedPlans.Count) Power Platform billing policy(ies) are linked only to environments managed in the Microsoft 365 admin center (from AIGOV.M365ManagedSpendingEnvironments), so they no longer bill Copilot Studio there and weren't judged: $($ManagedPlans -join ', '). Confirm each resource-based policy has a monthly limit, a per-agent limit and alerts.")
    }
    if ($NotJudged.Count -gt 0) {
        $Notes.Add("$($NotJudged.Count) spending policy(ies) returned no status or billing method and weren't judged: $($NotJudged -join '; ').")
    }
    if ($Possible.Count -gt 0) {
        $Notes.Add("The spending policy list holds $($Possible.Count) policy(ies) of a type the Graph API doesn't document, possibly Copilot Studio resource-based policies: $(($Possible | Sort-Object) -join ', '). Power Platform billing policies don't apply to environments such a policy covers, and the pack can't read which ones those are, so a Power Platform finding below may be covered. Add each covered environment to AIGOV.M365ManagedSpendingEnvironments.")
    }
    if (-not $PolicyListRead) {
        $Notes.Add('Power Platform billing policies don''t apply to environments covered by a Microsoft 365 resource-based spending policy; the spending policy list couldn''t be read, so list any such environment in AIGOV.M365ManagedSpendingEnvironments.')
    }

    $NoteText = if ($Notes.Count -gt 0) { " $(($Notes | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ' ')" } else { '' }

    if ($SourcesRead -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
            "Couldn't read pay-as-you-go billing from either source: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ').$NoteText"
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
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: $Covered pay-as-you-go billing target(s) have an Azure budget with alerts, but not everything could be read.$UnreadText$NoteText"
            return $null
        }
        # The pack can't read a resource-based policy, so Power Platform billing it replaced isn't a pass.
        if ($AllManaged -or ($Targets.Count -eq 0 -and $ManagedPlans.Count -gt 0)) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Not fully judged: $Covered pay-as-you-go billing target(s) have an Azure budget with alerts, and Power Platform billing for environments managed in the Microsoft 365 admin center wasn't judged.$NoteText"
            return $null
        }
        if ($NotJudged.Count -gt 0 -and $Targets.Count -eq 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no pay-as-you-go billing target was found, but not every spending policy could be judged.$NoteText"
            return $null
        }
        if ($Targets.Count -eq 0) {
            Add-MtTestResultDetail -Result "Well done. No enabled pay-as-you-go Copilot or Power Platform billing was found, so no Azure budget is needed.$NoteText"
        } else {
            Add-MtTestResultDetail -Result "Well done. All $Covered pay-as-you-go billing target(s) have an Azure budget that sends alerts.$NoteText"
        }
        return $true
    }

    $Result = "Found $($Findings.Count) of $($Targets.Count) pay-as-you-go billing target(s) with no Azure budget that alerts anyone. Budgets don't stop spending, but without one nobody hears about it until the invoice.$NoteText$UnreadText"
    $Result += "`n`n| Subscription | Resource group | Billed by | Issue |`n| --- | --- | --- | --- |"
    foreach ($Item in ($Findings | Sort-Object Subscription, ResourceGroup)) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Subscription) | $(ConvertTo-AIGovMarkdownCell -Text $Item.ResourceGroup) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Billing) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Issue) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
