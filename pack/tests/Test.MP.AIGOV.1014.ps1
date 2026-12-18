function Test-MPAIGOV1014 {
    <#
    .SYNOPSIS
    Finds groups backing a Copilot spending policy with no owner or no description.
    .DESCRIPTION
    A `selectedGroupsSpendingPolicy` scopes itself to one or more groups through the
    `assignedGroups` navigation property (`GET .../{id}/microsoft.graph.selectedGroupsSpendingPolicy/
    assignedGroups`), confirmed live 2026-11-06 against the test tenant. This test reads every
    enabled, group-scoped policy's assigned groups and flags any group with fewer than 2 owners
    (including the common case of zero) or a blank `description`: a spending-policy audience with no
    one accountable for its membership, or no recorded reason for its existence, is itself a
    governance gap, independent of the policy's own settings. Live run found all 8 distinct groups
    backing policies in the test tenant had zero owners.

    Only group-scoped policies have groups. An enabled policy whose @odata.type the API doesn't document
    (possibly a Copilot Studio resource-based policy) isn't judged and is listed; when such policies are the
    only enabled ones, the check skips as partial instead of passing.
    .EXAMPLE
    Test-MPAIGOV1014
    .EXAMPLE
    Test-MPAIGOV1014 -MinOwnerCount 1
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1014',
        Title        = 'Group backing a spending policy should have owners and a description',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Group',
        Severity     = 'Low',
        Permission   = ('Graph:Scope:CopilotCostManagement-Policy.Read.All', 'Graph:Scope:CopilotCostManagement-Assignment.Read.All', 'Graph:Scope:GroupMember.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Minimum number of owners a backing group should have. Defaults to 2 (redundancy, not a single point of failure).
        [MaesterParameter(Setting = 'AIGOV.MinGroupOwners')]
        [ValidateRange(0, 100)]
        [int] $MinOwnerCount = 2
    )

    try {
        Write-Verbose 'Reading enabled, group-scoped Copilot spending policies.'
        $Enabled = @(@(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status')
        ) | Where-Object { $_ -and [string]$_.status -eq 'enabled' })
        $Policies = @($Enabled | Where-Object { [string]$_.'@odata.type' -match '(?i)selectedGroupsSpendingPolicy$' })
        $NotJudged = @($Enabled | ForEach-Object { (Get-AIGovSpendingPolicyKind -Policy $_).Label } | Where-Object { $_ })
        $Documented = $Enabled.Count - $NotJudged.Count

        $GroupToPolicies = @{}
        foreach ($Policy in $Policies) {
            # Learn says assignedGroups supports no OData parameters. -Select with two or more fields was
            # seen to work live; it is undocumented behaviour.
            $AssignedGroups = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' `
                    -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups" `
                    -Select @('id', 'displayName', 'description')
            )
            foreach ($Group in $AssignedGroups) {
                $GroupId = [string]$Group.id
                if (-not $GroupToPolicies.ContainsKey($GroupId)) {
                    $GroupToPolicies[$GroupId] = [pscustomobject]@{
                        GroupId     = $GroupId
                        DisplayName = [string]$Group.displayName
                        Description = [string]$Group.description
                        Policies    = [System.Collections.Generic.List[string]]::new()
                    }
                }
                $GroupToPolicies[$GroupId].Policies.Add([string]$Policy.displayName)
            }
        }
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

    $NotJudgedText = ''
    if ($NotJudged.Count -gt 0) {
        $NotJudgedText = " $($NotJudged.Count) enabled spending policy(ies) have no documented groups: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }

    if ($GroupToPolicies.Count -eq 0) {
        if ($NotJudged.Count -gt 0 -and $Documented -eq 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no group-scoped spending policy was found, and the only enabled policies weren't judged.$NotJudgedText"
            return $null
        }
        Add-MtTestResultDetail -Result (
            "Well done. No group-scoped Copilot spending policies were found in the tenant.$NotJudgedText"
        )
        return $true
    }

    $Flagged = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($Group in $GroupToPolicies.Values) {
        try {
            $Owners = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$($Group.GroupId)/owners" -Select @('id'))
        } catch {
            $ErrorRecord = $_
        }
        if ($ErrorRecord) {
            if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
                Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                    "Couldn't read the owners of a spending policy group (403). Listing group owners needs GroupMember.Read.All."
                )
            } else {
                Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
            }
            return $null
        }

        $HasNoDescription = [string]::IsNullOrWhiteSpace($Group.Description)
        $HasTooFewOwners = $Owners.Count -lt $MinOwnerCount
        if (-not $HasNoDescription -and -not $HasTooFewOwners) { continue }

        $Flagged.Add([pscustomobject]@{
            GroupId     = $Group.GroupId
            DisplayName = $Group.DisplayName
            OwnerCount  = $Owners.Count
            HasDescription = -not $HasNoDescription
            Policies    = ($Group.Policies -join ', ')
        })
    }

    if ($Flagged.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. Every group backing a spending policy has at least $MinOwnerCount owner(s) and a description.$NotJudgedText"
        )
        return $true
    }

    $Result = "Found $($Flagged.Count) group(s) backing a spending policy with fewer than $MinOwnerCount owner(s) or no description.$NotJudgedText"
    $Result += "`n`n| Group ID | Display name | Owner count | Has description | Policies |"
    $Result += "`n| --- | --- | --- | --- | --- |"
    foreach ($Item in $Flagged) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = ConvertTo-AIGovMarkdownCell -Text $Name
        $Policies = ConvertTo-AIGovMarkdownCell -Text $Item.Policies
        $Result += "`n| $($Item.GroupId) | $Name | $($Item.OwnerCount) | $($Item.HasDescription) | $Policies |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
