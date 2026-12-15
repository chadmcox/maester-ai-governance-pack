function Test-MPAIGOV1079 {
    <#
    .SYNOPSIS
    Finds agent identities in groups you haven't approved, and in role-assignable groups.
    .DESCRIPTION
    Reads each agent identity's transitiveMemberOf (v1.0), so nested groups count. Membership of a role-assignable
    group always fails (High). Any other group fails (Medium) unless its object ID or display name matches an
    entry in AIGOV.ApprovedAgentGroups; use object IDs. A display name is still accepted for existing lists, but
    names aren't unique, so the result warns about each membership approved that way.

    With no approved list, role-assignable groups still fail; if there are only other memberships, the test skips
    and lists them. Directory roles are left to MT.1209, and agent users to MT.1210.
    .EXAMPLE
    Test-MPAIGOV1079
    .LINK
    https://learn.microsoft.com/graph/api/agentidentity-list-transitivememberof?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1079',
        Title        = 'Agent identities should only be members of approved groups',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'ServicePrincipal',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:GroupMember.Read.All', 'Graph:Application:AgentIdentity.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedAgentGroups')]
        [string[]]$ApprovedGroups = @()
    )

    try {
        $Identities = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' -Select @('id', 'displayName') | Where-Object { $_ -and $_.id })
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identities (403). Confirm the AgentIdentity.Read.All permission before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Memberships = @(
        foreach ($Identity in $Identities) {
            try {
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Identity.id)/microsoft.graph.agentIdentity/transitiveMemberOf" |
                    Where-Object { $_ -and [string]$_.'@odata.type' -eq '#microsoft.graph.group' } |
                    Select-Object @{ n = 'Agent identity'; e = { [string]$Identity.displayName } },
                        @{ n = 'Group'; e = { [string]$_.displayName } }, @{ n = 'Group ID'; e = { [string]$_.id } },
                        @{ n = 'Role-assignable'; e = { [string]$_.isAssignableToRole -eq 'true' } }
            } catch {
                Write-Verbose "Couldn't read memberships of $($Identity.id): $($_.Exception.Message)"
                $Unread.Add("memberships of $($Identity.displayName)")
            }
        }
    )

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }
    $Approved = @($ApprovedGroups | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    # An approved object ID must not match a group that only has that ID as its name.
    $NameEntries = @($Approved | Where-Object { -not ($_ -as [guid]) })
    $ByName = [System.Collections.Generic.List[object]]::new()
    $Findings = @(
        foreach ($Membership in $Memberships) {
            if ($Membership.'Role-assignable') { $Membership; continue }
            if ($Approved.Count -eq 0 -or (Test-AIGovApproved -Value $Membership.'Group ID' -Approved $Approved)) { continue }
            if (-not ($Membership.Group -as [guid]) -and (Test-AIGovApproved -Value $Membership.Group -Approved $NameEntries)) {
                $ByName.Add($Membership)
                continue
            }
            $Membership
        }
    )
    $NameWarning = if ($ByName.Count -gt 0) {
        "`n`n**Warning:** $($ByName.Count) membership(s) are approved by group display name, which another group can copy. Replace the name with the group ID in AIGOV.ApprovedAgentGroups.`n`n" +
        ($ByName | Sort-Object 'Agent identity', Group | ConvertTo-AIGovMarkdownTable -Property 'Agent identity', 'Group', 'Group ID')
    } else { '' }

    if ($Findings.Count -gt 0) {
        $Severity = if ($Findings.'Role-assignable' -contains $true) { 'High' } else { 'Medium' }
        $Result = @(
            "Found $($Findings.Count) agent identity group membership(s) to remove or approve."
            $Findings | Sort-Object 'Agent identity', Group | ConvertTo-AIGovMarkdownTable -Property 'Agent identity', 'Group', 'Group ID', 'Role-assignable'
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $NameWarning + $UnreadText) -Severity $Severity
        return $false
    }

    if ($Approved.Count -eq 0 -and $Memberships.Count -gt 0) {
        $Table = $Memberships | Sort-Object 'Agent identity', Group | ConvertTo-AIGovMarkdownTable -Property 'Agent identity', 'Group', 'Group ID'
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No approved list is set. Review the memberships, then add approved group IDs to AIGOV.ApprovedAgentGroups.'
        ) -Result ("$($Memberships.Count) agent identity group membership(s), none role-assignable:`n`n$Table" + $UnreadText)
        return $null
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read is a finding, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. All $($Memberships.Count) group membership(s) of $($Identities.Count) agent identities are approved.$NameWarning"
    return $true
}
