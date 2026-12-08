function Test-MPAIGOV1070 {
    <#
    .SYNOPSIS
    Finds AI administration roles and agent-related groups that no active access review covers.
    .DESCRIPTION
    Reads every access review definition (GET identityGovernance/accessReviews/definitions, v1.0) and
    checks that an active one targets:

    - Each of AI Administrator, Agent ID Administrator and Agent Registry Administrator that has at
      least one active or eligible assignment.
    - Each group that a reachable agent or tool is assigned to (the groups MP.AIGOV.1021 checks).
    - Each group behind an enabled spending policy (the groups MP.AIGOV.1014 checks; beta API).

    It also reports entitlement management assignment policies for all agent identities
    (allowedTargetScope allDirectoryAgentIdentities) whose assignments never expire
    (GET identityGovernance/entitlementManagement/assignmentPolicies, v1.0). Policies that target specific or
    all service principals aren't evaluated.

    Active means a status of Initializing, NotStarted, Starting, InProgress, Completing or
    AutoReviewing. Reviews of guests only or inactive users only don't count. The check doesn't judge
    reviewers, how often the review recurs, whether decisions are applied, or whether it covers every
    kind of principal.

    Skips without Microsoft Entra ID P2 or ID Governance. A source that can't be read is listed, and a
    run with no findings but an unread source is skipped, not passed.
    .EXAMPLE
    Test-MPAIGOV1070
    .LINK
    https://learn.microsoft.com/graph/api/accessreviewset-list-definitions?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/accessreviews-scope-concept
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1070',
        Title        = 'AI administration roles and agent access groups should have an active access review',
        Product      = 'entra',
        Feature      = 'access-reviews',
        Area         = 'privileged-access',
        ResourceType = 'DirectoryRole',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-6(7)',
        Permission   = ('Graph:Application:AccessReview.Read.All', 'Graph:Application:RoleManagement.Read.Directory', 'Graph:Application:Organization.Read.All', 'Graph:Application:CopilotPackages.Read.All', 'Graph:Application:CopilotCostManagement-Policy.Read.All', 'Graph:Application:CopilotCostManagement-Assignment.Read.All', 'Graph:Application:Group.Read.All', 'Graph:Application:EntitlementManagement.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $Roles = [ordered]@{
        'd2562ede-74db-457e-a7b6-544e236ebb61' = 'AI Administrator'
        'db506228-d27e-4b7d-95e5-295956d6615f' = 'Agent ID Administrator'
        '6b942400-691f-4bf0-9d12-d8a254a2baf5' = 'Agent Registry Administrator'
    }
    $ActiveStatuses = 'Initializing', 'NotStarted', 'Starting', 'InProgress', 'Completing', 'AutoReviewing'

    try {
        $License = Get-MtLicenseInformation -Product EntraID
    } catch {
        Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        return $null
    }
    if ($License -notin 'P2', 'Governance') {
        Add-MtTestResultDetail -SkippedBecause NotLicensedEntraIDP2OrGovernance
        return $null
    }

    try {
        Write-Verbose 'Reading access review definitions.'
        $Definitions = @(
            $Skip = 0
            do {
                $Page = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'identityGovernance/accessReviews/definitions' `
                        -QueryParameters @{ '$top' = 100; '$skip' = $Skip } -DisableCache | Where-Object { $_ })
                $Page
                $Skip += 100
            } while ($Page.Count -eq 100)
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read access review definitions (403). Confirm the AccessReview.Read.All permission and, " +
                'for a delegated sign-in, a role that can read role reviews (for example Security Reader).'
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    # Query strings that name what each qualifying, active review looks at.
    $Queries = @(
        foreach ($Definition in $Definitions) {
            if ([string]$Definition.status -notin $ActiveStatuses) { continue }
            $Scope = $Definition.scope
            $Principals = @($Scope) + @($Scope.principalScopes) | Where-Object { $_ }
            $Narrow = @($Principals | Where-Object { $_.inactiveDuration -or [string]$_.query -match "userType eq 'Guest'" })
            if ($Narrow.Count -gt 0) { continue }
            @($Scope) + @($Scope.resourceScopes) + @($Definition.instanceEnumerationScope) |
                Where-Object { $_ -and $_.query } | ForEach-Object { [string]$_.query }
        }
    )

    $Unread = [System.Collections.Generic.List[string]]::new()

    # Roles with at least one active or eligible assignment.
    $AssignedRoles = @(
        foreach ($RoleId in $Roles.Keys) {
            $Filter = "roleDefinitionId eq '$RoleId'"
            $Holders = @()
            try {
                try {
                    $Holders += @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'roleManagement/directory/roleAssignmentScheduleInstances' -Filter $Filter -DisableCache)
                } catch {
                    $Holders += @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'roleManagement/directory/roleAssignments' -Filter $Filter -DisableCache)
                }
                $Holders += @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'roleManagement/directory/roleEligibilityScheduleInstances' -Filter $Filter -DisableCache)
            } catch {
                Write-Verbose "Couldn't read assignments for role $RoleId`: $($_.Exception.Message)"
                if (@($Holders | Where-Object { $_ }).Count -eq 0) { $Unread.Add("assignments of $($Roles[$RoleId])") }
                else { $Unread.Add("eligible assignments of $($Roles[$RoleId])") }
            }
            if (@($Holders | Where-Object { $_ }).Count -gt 0) { $RoleId }
        }
    )

    # Group ID -> what uses it.
    $PackageGroups = @{}
    try {
        $Packages = @(Get-AIGovCatalogPackage -Select @('id', 'displayName', 'elementTypes', 'availableTo', 'isBlocked'))
        $Candidates = @($Packages | Where-Object {
                $_ -and $_.id -and (Get-AIGovPackageKind -ElementTypes $_.elementTypes) -ne 'App' -and (Test-AIGovPackageUserAccessible -Package $_)
            })
        $FailedPackages = 0
        foreach ($Package in $Candidates) {
            try {
                $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "copilot/admin/catalog/packages/$($Package.id)" `
                    -Select @('id', 'allowedUsersAndGroups', 'acquireUsersAndGroups')
            } catch {
                Write-Verbose "Couldn't read package $($Package.id): $($_.Exception.Message)"
                $FailedPackages++
                continue
            }
            @($Detail.allowedUsersAndGroups) + @($Detail.acquireUsersAndGroups) |
                Where-Object { $_ -and [string]$_.resourceType -eq 'group' -and $_.resourceId } |
                ForEach-Object { [string]$_.resourceId } | Sort-Object -Unique |
                ForEach-Object { $PackageGroups[$_] = @($PackageGroups[$_]) + [string]$Package.displayName | Where-Object { $_ } }
        }
        if ($FailedPackages -gt 0) { $Unread.Add("$FailedPackages agent or tool package(s)") }
    } catch {
        Write-Verbose "Couldn't read the package catalog: $($_.Exception.Message)"
        $Unread.Add('agent and tool assignment groups (package catalog)')
    }

    $PolicyGroups = @{}
    $PolicyGroupNames = @{}
    try {
        $Policies = @(Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status') |
                Where-Object { [string]$_.status -eq 'enabled' -and [string]$_.'@odata.type' -match '(?i)selectedGroupsSpendingPolicy$' })
        foreach ($Policy in $Policies) {
            $Assigned = @(Invoke-MtGraphRequest -ApiVersion 'beta' `
                    -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups" `
                    -Select @('id', 'displayName'))
            foreach ($Group in @($Assigned | Where-Object { $_.id })) {
                $PolicyGroups[[string]$Group.id] = @($PolicyGroups[[string]$Group.id]) + [string]$Policy.displayName | Where-Object { $_ }
                $PolicyGroupNames[[string]$Group.id] = [string]$Group.displayName
            }
        }
    } catch {
        Write-Verbose "Couldn't read spending policies: $($_.Exception.Message)"
        $Unread.Add('spending policy groups')
    }

    $OpenPolicies = @()
    try {
        $OpenPolicies = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'identityGovernance/entitlementManagement/assignmentPolicies' `
                -QueryParameters @{ '$expand' = 'accessPackage' } -DisableCache |
                Where-Object { $_ -and [string]$_.allowedTargetScope -eq 'allDirectoryAgentIdentities' -and [string]$_.expiration.type -eq 'noExpiration' })
    } catch {
        Write-Verbose "Couldn't read access package assignment policies: $($_.Exception.Message)"
        $Unread.Add('access package assignment policies')
    }

    $Findings = @(
        foreach ($Policy in $OpenPolicies) {
            [pscustomobject]@{ Item = "$($Policy.accessPackage.displayName) / $($Policy.displayName)"; Type = 'Agent access package policy with no expiration'; 'Used by' = '-' }
        }
        foreach ($RoleId in $AssignedRoles) {
            $Covered = @($Queries | Where-Object { $_ -match 'roleManagement' -and $_ -match [regex]::Escape($RoleId) })
            if ($Covered.Count -eq 0) {
                [pscustomobject]@{ Item = $Roles[$RoleId]; Type = 'Directory role'; 'Used by' = '-' }
            }
        }
        foreach ($GroupId in @(@($PackageGroups.Keys) + @($PolicyGroups.Keys) | Sort-Object -Unique)) {
            if (@($Queries | Where-Object { $_ -match "groups/$([regex]::Escape($GroupId))\b" }).Count -gt 0) { continue }

            $Name = $PolicyGroupNames[$GroupId]
            if (-not $Name) {
                try {
                    $Name = [string](Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$GroupId" -Select @('id', 'displayName')).displayName
                } catch {
                    # A deleted group needs no review; MP.AIGOV.1021 reports it.
                    if (Test-AIGovNotFoundError -ErrorRecord $_) { continue }
                    Write-Verbose "Couldn't read group $GroupId`: $($_.Exception.Message)"
                }
            }
            $Types = @(
                if ($PackageGroups.ContainsKey($GroupId)) { 'Agent assignment group' }
                if ($PolicyGroups.ContainsKey($GroupId)) { 'Spending policy group' }
            )
            [pscustomobject]@{
                Item      = if ($Name) { "$Name ($GroupId)" } else { $GroupId }
                Type      = $Types -join ', '
                'Used by' = (@($PackageGroups[$GroupId]) + @($PolicyGroups[$GroupId]) | Where-Object { $_ } | Sort-Object -Unique) -join ', '
            }
        }
    )

    $UnreadText = if ($Unread.Count -gt 0) { "`n`nCouldn't read: $($Unread -join '; '). These aren't reflected in this result." } else { '' }

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) role(s) or group(s) with no active access review, or agent access package policies with no expiration."
            $Findings | ConvertTo-AIGovMarkdownTable -Property 'Item', 'Type', 'Used by'
            if ($Findings.Type -contains 'Directory role') {
                'With a delegated sign-in, Microsoft returns role reviews only to some roles (for example Security Reader). ' +
                'Global Reader isn''t one of them, so confirm your role before acting on a role finding.'
            }
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $UnreadText) -Severity 'Medium'
        return $false
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: everything that could be read has an active access review, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    $GroupCount = @(@($PackageGroups.Keys) + @($PolicyGroups.Keys) | Sort-Object -Unique).Count
    Add-MtTestResultDetail -Result (
        "Well done. $($AssignedRoles.Count) AI administration role(s) with assignments and $GroupCount agent-related group(s) " +
        'are covered by an active access review, or there are none to cover.'
    )
    return $true
}
