function Test-MPAIGOV1013 {
    <#
    .SYNOPSIS
    Finds enabled Copilot spending policies with no overall credit ceiling.
    .DESCRIPTION
    Reads every `spendingPolicy` from the beta Cost Management API. Each policy's `periodLimit`
    carries an `@odata.type` of either `#microsoft.graph.limitedCostManagementQuantity` (a real
    numeric `value` cap) or `#microsoft.graph.unlimitedCostManagementQuantity` (no cap at all).
    Flags any `enabled` policy whose `periodLimit` is unlimited: an unbounded policy has no ceiling
    to catch runaway Copilot/agent consumption, regardless of how tightly its audience is scoped.
    A `disabled` policy is not currently in effect and is excluded. This is a live, confirmed
    property (not a guess) -- 7 of 8 enabled policies in the test tenant were unlimited this way.

    The rule applies to any policy type. A policy whose @odata.type isn't allUsersSpendingPolicy or
    selectedGroupsSpendingPolicy (possibly a Copilot Studio resource-based policy, which the API doesn't
    document) is judged when it returns a readable periodLimit; otherwise it is listed as not judged. When
    such policies are the only enabled ones and nothing is found, the check skips as partial.
    .EXAMPLE
    Test-MPAIGOV1013
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/spendingpolicy-list
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1013',
        Title        = 'Enabled spending policy should have a credit ceiling',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        Permission   = 'Graph:Scope:CopilotCostManagement-Policy.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading Copilot spending policies for enabled policies with no credit ceiling.'
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status', 'periodLimit', 'perUserLimit')
        )
    } catch {
        $ErrorRecord = $_
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovCostManagementSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    if ($Policies.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No Copilot spending policies were found in the tenant.'
        return $true
    }

    $Unlimited = [System.Collections.Generic.List[pscustomobject]]::new()
    $Unread = [System.Collections.Generic.List[string]]::new()
    $NotJudged = [System.Collections.Generic.List[string]]::new()
    $Judged = 0
    foreach ($Policy in $Policies) {
        if ([string]$Policy.status -ne 'enabled') { continue }
        $Kind = Get-AIGovSpendingPolicyKind -Policy $Policy

        # A missing or unreadable limit is neither a ceiling nor "no ceiling".
        $Period = Get-AIGovSpendingLimit -Limit $Policy.periodLimit
        if (-not $Period.Known) {
            if ($Kind.Documented) {
                $Unread.Add((ConvertTo-AIGovMarkdownCell -Text $Policy.displayName))
            } else {
                $NotJudged.Add($Kind.Label)
            }
            continue
        }
        $Judged++
        if (-not $Period.Unlimited) { continue }

        $PerUserType = [string]$Policy.perUserLimit.'@odata.type'
        $PerUserText = if ($PerUserType -match '(?i)unlimitedCostManagementQuantity$') {
            'Unlimited'
        } elseif (-not $Kind.Documented -and $null -eq $Policy.perUserLimit) {
            "(none returned for type $($Kind.Type))"
        } else {
            "$($Policy.perUserLimit.value) $($Policy.perUserLimit.unit)"
        }

        $Unlimited.Add([pscustomobject]@{
            PolicyId    = [string]$Policy.id
            DisplayName = [string]$Policy.displayName
            PerUserLimit = $PerUserText
        })
    }

    $UnreadText = if ($Unread.Count -gt 0) { " $($Unread.Count) enabled policy(ies) returned no readable periodLimit: $($Unread -join ', ')." } else { '' }
    if ($NotJudged.Count -gt 0) {
        $UnreadText += " $($NotJudged.Count) enabled policy(ies) returned no readable periodLimit and weren't judged: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }

    # A check never passes on a policy it couldn't judge when that's all there is.
    if ($Unlimited.Count -eq 0 -and ($Unread.Count -gt 0 -or ($NotJudged.Count -gt 0 -and $Judged -eq 0))) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no policy without a ceiling was found, but not every policy could be judged.$UnreadText"
        return $null
    }

    if ($Unlimited.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. Every enabled Copilot spending policy has a credit ceiling.$UnreadText"
        )
        return $true
    }

    $Result = "Found $($Unlimited.Count) enabled Copilot spending policy/policies with no overall credit ceiling.$UnreadText"
    $Result += "`n`n| Policy ID | Display name | Per-user limit |"
    $Result += "`n| --- | --- | --- |"
    foreach ($Item in $Unlimited) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = ConvertTo-AIGovMarkdownCell -Text $Name
        $Result += "`n| $($Item.PolicyId) | $Name | $($Item.PerUserLimit) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
