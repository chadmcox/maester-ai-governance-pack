function Test-MPAIGOV1089 {
    <#
    .SYNOPSIS
    Finds Copilot Studio environments that can draw Copilot Credits from the tenant pool without a cap.
    .DESCRIPTION
    Reads environments and Copilot Studio agents from the Power Platform inventory in Azure Resource Graph,
    then the Copilot Credit allocation and enforcement rules of every environment from the Power Platform API
    (GET licensing/allocationsByEnvironment, api-version 2024-10-01, currency type MCSMessages), with
    Maester's Azure sign-in.

    An environment that holds at least one Copilot Studio agent is reported when the TenantPool enforcement
    rule (Draw from the available capacity in my tenant) is on. A missing allocation or a missing TenantPool
    rule counts as on, because Microsoft turns the draw on by default for environments with no allocation
    configuration. Microsoft's guidance is to allocate a defined amount and turn the draw off, so one
    environment can't use up shared prepaid capacity. Environments you list in
    AIGOV.ApprovedTenantPoolEnvironments (ID or display name, wildcards allowed) are left out and counted.

    Every agent in the inventory is accounted for. An agent whose environmentId is missing, or names an
    environment that the environment inventory didn't return, can't be assessed: the result lists how many
    agents and which environment IDs, and a result with no finding then skips as partial instead of passing.

    Skips when the inventory or the allocations can't be read. In US government clouds the inventory leaves
    out some agents, so a clean result there skips as partial.

    Copilot Studio spending can instead be managed in the Microsoft 365 admin center with a resource-based
    spending policy. For the environments it covers, Power Platform capacity allocations and linked billing
    plans no longer apply. The Graph API doesn't document resource-based policies, so the pack can't read
    which environments they cover. Environments you list in AIGOV.M365ManagedSpendingEnvironments (ID or
    display name, wildcards allowed) are left out and listed, with a reminder to confirm the policy's monthly
    limit, per-agent limit and alerts. The single value '*' means an All environments policy exists: no
    environment is judged and the check skips. The check also reads the spending policy list: a policy whose
    @odata.type isn't one of the two documented identity-based types is named as a possible resource-based
    policy, and findings stay findings with that note. If the list can't be read, the result says so.
    .PARAMETER ApprovedEnvironments
    Environment IDs or display names allowed to draw from the tenant pool.
    .PARAMETER M365ManagedEnvironments
    Environment IDs or display names whose Copilot Studio spending a Microsoft 365 resource-based spending
    policy manages. '*' means every environment.
    .EXAMPLE
    Test-MPAIGOV1089
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/guidance/govern-credit-consumption
    .LINK
    https://learn.microsoft.com/rest/api/power-platform/licensing/allocations-by-environment/list-allocations-by-environment
    .LINK
    https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1089',
        Title        = 'Copilot Studio environments should not draw Copilot Credits from the tenant pool without a cap',
        Product      = 'azure',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        Service      = ('Graph', 'Azure'),
        Permission   = ('Graph:Role:AI Reader | Graph:Role:Global Reader', 'PowerPlatform:Delegated:Licensing.Allocations.Read | Graph:Role:Power Platform Administrator', 'Graph:Scope:CopilotCostManagement-Policy.Read.All'),
        Tag          = ('AIGOV.Cost', 'AIGOV.Environments'),
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedTenantPoolEnvironments')]
        [string[]] $ApprovedEnvironments = @(),

        [MaesterParameter(Setting = 'AIGOV.M365ManagedSpendingEnvironments')]
        [string[]] $M365ManagedEnvironments = @()
    )

    $M365ManagedEnvironments = @($M365ManagedEnvironments | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($M365ManagedEnvironments -contains '*') {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "AIGOV.M365ManagedSpendingEnvironments is '*': a Microsoft 365 resource-based spending policy covers all environments, so Power Platform " +
            "allocations and the tenant-pool draw don't apply to Copilot Studio, and no environment was judged by them. The pack can't read " +
            'resource-based policies. In the Microsoft 365 admin center (Copilot > Cost Management), confirm the policy has a monthly limit, a ' +
            'per-agent limit and alerts.'
        )
        return $null
    }

    try {
        $Inventory = Get-AIGovCopilotStudioAgent
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for the Power Platform inventory." -SkippedError $_
        return $null
    }
    if ($null -eq $Inventory) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (Get-AIGovPowerPlatformSkipMessage)
        return $null
    }

    $KnownEnvironments = @{}
    foreach ($Environment in @($Inventory.Environments)) {
        $EnvId = ([string]$Environment.environmentId).ToLowerInvariant()
        if ($EnvId) { $KnownEnvironments[$EnvId] = $true }
    }
    $AgentCount = @{}
    $UnresolvedEnvironments = @{}
    $NoEnvironment = 0
    foreach ($Agent in @($Inventory.Agents)) {
        $EnvId = ([string]$Agent.environmentId).ToLowerInvariant()
        if (-not $EnvId) { $NoEnvironment++; continue }
        $AgentCount[$EnvId] = 1 + [int]$AgentCount[$EnvId]
        if (-not $KnownEnvironments.ContainsKey($EnvId)) { $UnresolvedEnvironments[$EnvId] = 1 + [int]$UnresolvedEnvironments[$EnvId] }
    }

    # Agents that can't be tied to a returned environment aren't assessed. Say so, so they never vanish silently.
    $Unassessed = ''
    $UnresolvedAgents = $NoEnvironment + [int](@($UnresolvedEnvironments.Values) | Measure-Object -Sum).Sum
    if ($UnresolvedAgents -gt 0) {
        $Unassessed = "$UnresolvedAgents Copilot Studio agent(s) weren't assessed because their environment isn't in the returned environment inventory"
        $Ids = @($UnresolvedEnvironments.Keys | Sort-Object)
        $Parts = @()
        if ($Ids.Count -gt 0) {
            $Shown = ($Ids | Select-Object -First 10 | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', '
            if ($Ids.Count -gt 10) { $Shown += ", and $($Ids.Count - 10) more" }
            $Parts += "$($Ids.Count) unresolved environment ID(s): $Shown"
        }
        if ($NoEnvironment -gt 0) { $Parts += "$NoEnvironment with no environment ID" }
        $Unassessed += " ($($Parts -join '; ')). The inventory may lag, or the identity may not see those environments."
    }
    $Gap = (@($Unassessed, [string]$Inventory.CoverageGap) | Where-Object { $_ }) -join ' '
    $Gap = if ($Gap) { " $Gap" } else { '' }

    $InScope = @($Inventory.Environments | Where-Object { $AgentCount.ContainsKey(([string]$_.environmentId).ToLowerInvariant()) })
    if ($InScope.Count -eq 0) {
        if ($Gap) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no returned environment holds Copilot Studio agents.$Gap"
            return $null
        }
        Add-MtTestResultDetail -Result 'Well done. No environment holds Copilot Studio agents, so none can draw Copilot Credits for them.'
        return $true
    }

    # Environments a Microsoft 365 resource-based policy covers aren't governed by Power Platform allocations.
    $Managed = [System.Collections.Generic.List[string]]::new()
    $ToJudge = @(
        foreach ($Environment in $InScope) {
            $EnvId = ([string]$Environment.environmentId).ToLowerInvariant()
            $Name = [string]$Environment.environmentName
            if ($M365ManagedEnvironments.Count -gt 0 -and
                ((Test-AIGovApproved -Value $EnvId -Approved $M365ManagedEnvironments) -or (Test-AIGovApproved -Value $Name -Approved $M365ManagedEnvironments))) {
                $Managed.Add($(if ($Name) { $Name } else { $EnvId }))
                continue
            }
            $Environment
        }
    )
    $ManagedText = ''
    if ($Managed.Count -gt 0) {
        $Shown = ($Managed | Sort-Object | Select-Object -First 10 | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', '
        if ($Managed.Count -gt 10) { $Shown += ", and $($Managed.Count - 10) more" }
        $ManagedText = " $($Managed.Count) environment(s) are managed in the Microsoft 365 admin center (from AIGOV.M365ManagedSpendingEnvironments), " +
            "so Power Platform allocations don't apply and they weren't judged: $Shown. Confirm each resource-based policy has a monthly limit, a per-agent limit and alerts."
    }
    if ($ToJudge.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "No environment was judged by Power Platform allocations.$ManagedText$Gap"
        return $null
    }

    # The Graph API documents only the two identity-based policy types; any other type may be resource-based.
    $PolicyNote = ''
    try {
        $Possible = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' -Select @('id', 'displayName', 'status') |
                Where-Object { $_ -and [string]$_.status -ne 'disabled' } |
                ForEach-Object {
                    $Kind = Get-AIGovSpendingPolicyKind -Policy $_
                    if ($Kind.Kind -eq 'Other') { "$(if ($_.displayName) { [string]$_.displayName } else { [string]$_.id }) ($($Kind.Type))" }
                }
        )
        if ($Possible.Count -gt 0) {
            $PolicyNote = " The spending policy list holds $($Possible.Count) policy(ies) of a type the Graph API doesn't document, possibly Copilot Studio " +
                "resource-based policies: $(($Possible | Sort-Object | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', '). Power Platform allocations don't apply to " +
                "environments such a policy covers, and the pack can't read which ones those are, so an environment below may be covered. Add each covered environment to AIGOV.M365ManagedSpendingEnvironments."
        }
    } catch {
        Write-Verbose "Couldn't read spending policies: $($_.Exception.Message)"
        $PolicyNote = " Power Platform allocations don't apply to environments covered by a Microsoft 365 resource-based spending policy; the spending policy list couldn't be read, so list any such environment in AIGOV.M365ManagedSpendingEnvironments."
    }

    try {
        $Allocations = Invoke-AIGovPowerPlatformGet -Path 'licensing/allocationsByEnvironment?api-version=2024-10-01'
    } catch {
        Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        return $null
    }
    if ($null -eq $Allocations) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
            "Couldn't read Copilot Credit allocations from the Power Platform API (401 or 403). The signed-in identity needs the Power Platform " +
            'administrator role, or Licensing.Allocations.Read for an app registration.'
        )
        return $null
    }
    $ByEnvironment = @{}
    foreach ($Entry in @($Allocations)) {
        if ($Entry.environmentId) { $ByEnvironment[([string]$Entry.environmentId).ToLowerInvariant()] = $Entry }
    }

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $Approved = 0
    foreach ($Environment in $ToJudge) {
        $EnvId = ([string]$Environment.environmentId).ToLowerInvariant()
        $Name = [string]$Environment.environmentName
        if ((Test-AIGovApproved -Value $EnvId -Approved $ApprovedEnvironments) -or (Test-AIGovApproved -Value $Name -Approved $ApprovedEnvironments)) {
            $Approved++
            continue
        }
        $Credits = $null
        if ($ByEnvironment.ContainsKey($EnvId)) {
            $Credits = @($ByEnvironment[$EnvId].currencyAllocations | Where-Object { [string]$_.currencyType -eq 'MCSMessages' }) | Select-Object -First 1
        }
        $Allocated = if ($Credits) { [double]$Credits.allocated } else { 0 }
        $Rules = @($Credits.enforcementRules | Where-Object { $null -ne $_ })
        $Pool = $Rules | Where-Object { [string]$_.ruleType -eq 'TenantPool' } | Select-Object -First 1
        $PayGo = $Rules | Where-Object { [string]$_.ruleType -eq 'PayGo' } | Select-Object -First 1
        $PoolOn = if ($Pool) { [bool]$Pool.enabled } else { $true }
        if (-not $PoolOn) { continue }

        $Issue = if ($Allocated -le 0) {
            'No Copilot Credit allocation, and it draws from the tenant pool with no cap'
        } else {
            'Its allocation is not a cap: it draws from the tenant pool when the allocation runs out'
        }
        $Findings.Add([pscustomobject]@{
                Environment = $Name
                Type        = [string]$Environment.environmentType
                Agents      = $AgentCount[$EnvId]
                Allocated   = $Allocated
                Draw        = if ($Pool) { 'On' } else { 'On (default)' }
                PayGo       = if ($PayGo -and [bool]$PayGo.enabled) { 'On' } else { 'Off' }
                Issue       = $Issue
            })
    }

    $Summary = "$($InScope.Count) environment(s) hold Copilot Studio agents"
    if ($Approved -gt 0) { $Summary += "; $Approved approved in AIGOV.ApprovedTenantPoolEnvironments were left out" }
    $Summary += ".$ManagedText$PolicyNote"

    if ($Findings.Count -eq 0) {
        if ($Gap) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: every environment that was checked is capped at its allocation. $Summary$Gap"
            return $null
        }
        Add-MtTestResultDetail -Result "Well done. Every environment with Copilot Studio agents is capped at its Copilot Credit allocation. $Summary"
        return $true
    }

    $Result = "Found $($Findings.Count) environment(s) with Copilot Studio agents that can draw Copilot Credits from the tenant pool without a cap. $Summary$Gap"
    $Result += "`n`n| Environment | Type | Agents | Allocated credits | Draw from tenant | Pay-as-you-go | Issue |"
    $Result += "`n| --- | --- | --- | --- | --- | --- | --- |"
    foreach ($Item in ($Findings | Sort-Object Environment)) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Environment) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Type) | $($Item.Agents) | $($Item.Allocated) | $($Item.Draw) | $($Item.PayGo) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Issue) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
