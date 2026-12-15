function Test-MPAIGOV1034 {
    <#
    .SYNOPSIS
    Finds AI administration roles held permanently, by guests or non-human principals, or by too many people.
    .DESCRIPTION
    Covers three Microsoft Entra built-in roles that control Copilot and agents, all labeled
    privileged in the Entra roles reference:

    - AI Administrator (d2562ede-74db-457e-a7b6-544e236ebb61): manages all Copilot settings, the
      Integrated apps agent catalog, admin consent request policies, and the full lifecycle of agent
      identities, blueprints and agent users.
    - Agent ID Administrator (db506228-d27e-4b7d-95e5-295956d6615f): manages every agent identity,
      blueprint, blueprint principal and agent user.
    - Agent Registry Administrator (6b942400-691f-4bf0-9d12-d8a254a2baf5): manages the Agent Registry.

    Reads GET /roleManagement/directory/roleAssignmentScheduleInstances (active) and
    roleEligibilityScheduleInstances (PIM eligible) filtered to each role, with the principal expanded.
    A group that holds a role is replaced by its transitive members (GET /groups/{id}/transitiveMembers), who
    are checked and counted like direct holders. A finding is any of:

    - Permanent active assignment: assignmentType 'Assigned' with no endDateTime. Microsoft's agent
      prerequisites guidance recommends PIM just-in-time activation for AI Administrator. (High)
    - Held, or eligible to be held, by a guest user, directly or through a group. (High)
    - Held by a service principal, directly or through a group. MT.1209 already covers agent identities holding
      privileged roles; this catches other apps. (High)
    - More distinct active or eligible holders than MaxHoldersPerRole (default 3). (Medium)

    When eligible assignments or a group's members can't be read and nothing else is found, the test skips.
    Users who are only eligible for membership of a group through PIM for Groups aren't read.

    When the schedule API isn't available (for example no Entra ID P2), the test falls back to
    GET /roleManagement/directory/roleAssignments, can't tell permanent from activated, and says so.
    AI Reader is not included: it can't change settings.
    .EXAMPLE
    Test-MPAIGOV1034
    .EXAMPLE
    Test-MPAIGOV1034 -MaxHoldersPerRole 5
    .LINK
    https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#ai-administrator
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/agent-essentials/agent-prerequisites#control-access-to-sensitive-roles-with-privileged-identity-management
    .LINK
    https://learn.microsoft.com/graph/api/rbacapplication-list-roleeligibilityscheduleinstances?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/api/group-list-transitivemembers?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1034',
        Title        = 'AI administration roles should be eligible through PIM and held by a small number of internal users',
        Product      = 'entra',
        Feature      = 'roles',
        Area         = 'privileged-access',
        ResourceType = 'DirectoryRole',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6(5)',
        Permission   = ('Graph:Application:RoleManagement.Read.Directory', 'Graph:Application:User.Read.All', 'Graph:Application:GroupMember.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The most distinct principals that should hold each AI administration role.
        [MaesterParameter(Setting = 'AIGOV.MaxAiAdminRoleHolders')]
        [ValidateRange(1, 100)]
        [int]$MaxHoldersPerRole = 3
    )

    $Roles = [ordered]@{
        'd2562ede-74db-457e-a7b6-544e236ebb61' = 'AI Administrator'
        'db506228-d27e-4b7d-95e5-295956d6615f' = 'Agent ID Administrator'
        '6b942400-691f-4bf0-9d12-d8a254a2baf5' = 'Agent Registry Administrator'
    }

    $UsedFallback = $false
    try {
        Write-Verbose 'Reading active role assignment schedule instances for the AI administration roles.'
        $Assignments = @(
            foreach ($RoleId in $Roles.Keys) {
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'roleManagement/directory/roleAssignmentScheduleInstances' `
                    -Filter "roleDefinitionId eq '$RoleId'" -QueryParameters @{ '$expand' = 'principal' } -DisableCache
            }
        )
    } catch {
        $ScheduleError = $_
    }

    if ($ScheduleError) {
        if ($ScheduleError.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read role assignments (403). Confirm the RoleManagement.Read.Directory permission before re-running this check."
            )
            return $null
        }
        Write-Verbose "Schedule instances unavailable ($($ScheduleError.Exception.Message)); falling back to roleAssignments."
        $UsedFallback = $true
        try {
            $Assignments = @(
                foreach ($RoleId in $Roles.Keys) {
                    Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'roleManagement/directory/roleAssignments' `
                        -Filter "roleDefinitionId eq '$RoleId'" -QueryParameters @{ '$expand' = 'principal' } -DisableCache
                }
            )
        } catch {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
            return $null
        }
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Eligible = @()
    try {
        Write-Verbose 'Reading eligible role assignments for the AI administration roles.'
        $Eligible = @(
            foreach ($RoleId in $Roles.Keys) {
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'roleManagement/directory/roleEligibilityScheduleInstances' `
                    -Filter "roleDefinitionId eq '$RoleId'" -QueryParameters @{ '$expand' = 'principal' } -DisableCache
            }
        )
    } catch {
        Write-Verbose "Couldn't read eligible assignments: $($_.Exception.Message)"
        $Unread.Add('eligible assignments (Microsoft Entra ID P2 and RoleManagement.Read.Directory are needed)')
    }

    $All = @(
        @($Assignments | Where-Object { $null -ne $_ } | ForEach-Object { @{ Source = $_; Kind = 'active' } })
        @($Eligible | Where-Object { $null -ne $_ } | ForEach-Object { @{ Source = $_; Kind = 'eligible' } })
    )

    # A group that holds a role gives it to every member, so judge the members.
    $Members = @{}
    foreach ($Group in @($All | Where-Object { $_.Source.principal.'@odata.type' -eq '#microsoft.graph.group' })) {
        $Id = [string]$Group.Source.principalId
        if ($Members.ContainsKey($Id)) { continue }
        try {
            $Members[$Id] = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$Id/transitiveMembers" -DisableCache |
                    Where-Object { $_ -and $_.id -and $_.'@odata.type' -ne '#microsoft.graph.group' })
        } catch {
            Write-Verbose "Couldn't read members of group $Id`: $($_.Exception.Message)"
            $Members[$Id] = $null
            $Unread.Add("members of group $($Group.Source.principal.displayName)")
        }
    }

    $Entries = @(
        foreach ($Item in $All) {
            $Source = $Item.Source
            $Id = [string]$Source.principalId
            $IsPermanent = $Item.Kind -eq 'active' -and (-not $UsedFallback) -and [string]$Source.assignmentType -eq 'Assigned' -and $null -eq $Source.endDateTime
            $Expanded = $Source.principal.'@odata.type' -eq '#microsoft.graph.group' -and $null -ne $Members[$Id]
            @{ RoleId = [string]$Source.roleDefinitionId; Kind = $Item.Kind; Id = $Id; Object = $Source.principal; Via = ''
                IsPermanent = $IsPermanent; IsHolder = -not $Expanded }
            if ($Expanded) {
                foreach ($Member in $Members[$Id]) {
                    @{ RoleId = [string]$Source.roleDefinitionId; Kind = $Item.Kind; Id = [string]$Member.id; Object = $Member
                        Via = [string]$Source.principal.displayName; IsPermanent = $false; IsHolder = $true }
                }
            }
        }
    )

    # Expanded directory objects can omit the user-only userType property.
    $UserTypeById = @{}
    try {
        foreach ($Id in @($Entries | Where-Object {
                    $_.Object.'@odata.type' -eq '#microsoft.graph.user' -and -not $_.Object.userType
                } | ForEach-Object { $_.Id } | Select-Object -Unique)) {
            $User = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "users/$Id" -Select @('id', 'userType') -DisableCache
            if ([string]$User.userType -notin 'Member', 'Guest') {
                Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                    'An explicit user read did not return userType. Guest role-holder classification cannot be established.'
                )
                return $null
            }
            $UserTypeById[[string]$Id] = [string]$User.userType
        }
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Rows = @(
        foreach ($Entry in $Entries) {
            [pscustomobject]@{
                Role          = $Roles[$Entry.RoleId]
                PrincipalId   = $Entry.Id
                Principal     = if ($Entry.Object.userPrincipalName) { [string]$Entry.Object.userPrincipalName } else { [string]$Entry.Object.displayName }
                PrincipalType = ([string]$Entry.Object.'@odata.type') -replace '^#microsoft\.graph\.', ''
                Assignment    = $Entry.Kind
                Via           = $Entry.Via
                IsGuest       = [string]$Entry.Object.userType -eq 'Guest' -or $UserTypeById[$Entry.Id] -eq 'Guest'
                IsPermanent   = $Entry.IsPermanent
                IsHolder      = $Entry.IsHolder
            }
        }
    )

    $Findings = @(
        $Rows | ForEach-Object {
            $Reasons = @(
                if ($_.IsPermanent) { 'permanent active assignment' }
                if ($_.IsGuest) { 'guest user' }
                if ($_.PrincipalType -match '^servicePrincipal|^agent') { 'held by a non-human principal' }
            )
            if ($Reasons.Count -gt 0) { $_ | Select-Object Role, Principal, PrincipalType, Assignment, Via, @{ n = 'Reason'; e = { $Reasons -join '; ' } } }
        }
    )

    $Crowded = @(
        $Rows | Where-Object IsHolder | Group-Object -Property Role | ForEach-Object {
            $Holders = @($_.Group | Select-Object -ExpandProperty PrincipalId -Unique).Count
            if ($Holders -gt $MaxHoldersPerRole) {
                [pscustomobject]@{
                    Role     = $_.Name
                    Holders  = $Holders
                    Active   = @($_.Group | Where-Object Assignment -EQ 'active' | Select-Object -ExpandProperty PrincipalId -Unique).Count
                    Eligible = @($_.Group | Where-Object Assignment -EQ 'eligible' | Select-Object -ExpandProperty PrincipalId -Unique).Count
                }
            }
        }
    )

    $ActiveCount = @($Assignments | Where-Object { $null -ne $_ }).Count
    $EligibleCount = @($Eligible | Where-Object { $null -ne $_ }).Count
    $FallbackNote = if ($UsedFallback) {
        "`n`nPIM schedule data wasn't available, so this run can't tell permanent assignments from activated ones. " +
        'Check the roles in Privileged Identity Management.'
    } else { '' }
    $UnreadNote = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }
    $GroupNote = if ($Members.Count -gt 0) {
        "`n`nMembers of role-holding groups were checked. Users who are only eligible for membership through PIM for Groups aren't read."
    } else { '' }

    if ($Findings.Count -eq 0 -and $Crowded.Count -eq 0 -and $UsedFallback -and $ActiveCount -gt 0) {
        # Without PIM schedule data every assignment could be permanent, so a pass would claim
        # something this run couldn't measure.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: PIM schedule data wasn't available (Microsoft Entra ID P2 and RoleManagement.Read.Directory are needed), " +
            "so this run can't tell whether the $ActiveCount active assignment(s) to AI administration roles are permanent. " +
            'No guest, non-human or over-crowded holder was found. Check the roles in Privileged Identity Management.'
        )
        return $null
    }

    if ($Findings.Count -eq 0 -and $Crowded.Count -eq 0 -and $Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing was found in what could be read, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    if ($Findings.Count -eq 0 -and $Crowded.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. $ActiveCount active and $EligibleCount eligible assignment(s) to AI administration roles; none is permanent, " +
            "held by a guest or a non-human principal, and no role has more than $MaxHoldersPerRole holder(s).$FallbackNote$GroupNote"
        )
        return $true
    }

    $Severity = if ($Findings.Count -gt 0) { 'High' } else { 'Medium' }
    $Parts = @(
        "Found $($Findings.Count) risky assignment(s) and $($Crowded.Count) role(s) with more than $MaxHoldersPerRole holder(s)."
        if ($Findings.Count -gt 0) {
            $Findings | ConvertTo-AIGovMarkdownTable -Property 'Role', 'Principal', 'PrincipalType', 'Assignment', 'Via', 'Reason'
        }
        if ($Crowded.Count -gt 0) {
            $Crowded | ConvertTo-AIGovMarkdownTable -Property 'Role', 'Holders', 'Active', 'Eligible'
        }
    )
    Add-MtTestResultDetail -Result (($Parts -join "`n`n") + $FallbackNote + $UnreadNote + $GroupNote) -Severity $Severity
    return $false
}
