function Test-MPAIGOV1078 {
    <#
    .SYNOPSIS
    Finds application roles and delegated grants on blueprint principals that you haven't approved.
    .DESCRIPTION
    A grant on a blueprint principal can be inherited by its agent identities, so review it as a grant to all of
    them. Reads appRoleAssignments and oauth2PermissionGrants of every agent identity blueprint principal (v1.0),
    for every resource API, and names app roles from the resource service principal.

    A grant fails when "blueprint app ID|resource app ID|permission" doesn't match an entry in
    AIGOV.ApprovedBlueprintPrincipalGrants (wildcards allowed, for example
    *|00000003-0000-0000-c000-000000000000|User.Read for Microsoft Graph). With no approved list the test skips
    and prints the current grants.

    For existing lists, "blueprint app ID|resource name|permission" is still accepted, and the result warns about
    each grant approved that way: display names aren't unique, so another app can carry the same name.

    MP.AIGOV.1022 reports broad Microsoft Graph permissions; this test covers every grant on every API.
    .EXAMPLE
    Test-MPAIGOV1078
    .LINK
    https://learn.microsoft.com/graph/api/serviceprincipal-list-approleassignments?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/entra/agent-id/concept-inheritable-permissions
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1078',
        Title        = 'Grants on agent identity blueprint principals should be approved',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'ServicePrincipal',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:Directory.Read.All', 'Graph:Application:AgentIdentityBlueprintPrincipal.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedBlueprintPrincipalGrants')]
        [string[]]$ApprovedGrants = @()
    )

    try {
        $Principals = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal' -Select @('id', 'displayName', 'appId') | Where-Object { $_ -and $_.id })
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identity blueprint principals (403). Confirm the AgentIdentityBlueprintPrincipal.Read.All permission before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Resources = @{}
    $Grants = @(
        foreach ($Principal in $Principals) {
            try {
                $Assignments = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Principal.id)/appRoleAssignments" | Where-Object { $_ })
                $Delegated = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Principal.id)/oauth2PermissionGrants" | Where-Object { $_ })
                foreach ($ResourceId in @(@($Assignments) + @($Delegated) | ForEach-Object { [string]$_.resourceId } | Sort-Object -Unique)) {
                    if (-not $Resources.ContainsKey($ResourceId)) {
                        $Resources[$ResourceId] = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$ResourceId" -Select @('id', 'appId', 'displayName', 'appRoles')
                    }
                }
            } catch {
                Write-Verbose "Couldn't read grants of $($Principal.id): $($_.Exception.Message)"
                $Unread.Add("grants of $($Principal.displayName)")
                continue
            }
            @(
                $Assignments | Select-Object @{ n = 'ResourceId'; e = { [string]$_.resourceId } }, @{ n = 'Type'; e = { 'Application' } },
                    @{ n = 'Permission'; e = {
                            $RoleId = [string]$_.appRoleId
                            $Role = @($Resources[[string]$_.resourceId].appRoles | Where-Object { [string]$_.id -eq $RoleId })
                            if ($Role.Count -gt 0) { [string]$Role[0].value } else { $RoleId }
                        } }
                foreach ($Grant in $Delegated) {
                    [string]$Grant.scope -split '\s+' | Where-Object { $_ } | Select-Object @{ n = 'ResourceId'; e = { [string]$Grant.resourceId } },
                        @{ n = 'Type'; e = { if ([string]$Grant.consentType -eq 'Principal') { 'Delegated (one user)' } else { 'Delegated' } } },
                        @{ n = 'Permission'; e = { $_ } }
                }
            ) | Select-Object @{ n = 'Blueprint principal'; e = { [string]$Principal.displayName } },
                @{ n = 'App ID'; e = { [string]$Principal.appId } },
                @{ n = 'Resource'; e = { [string]$Resources[$_.ResourceId].displayName } },
                @{ n = 'Resource app ID'; e = { [string]$Resources[$_.ResourceId].appId } }, Type, Permission
        }
    )

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }
    $Approved = @($ApprovedGrants | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($Grants.Count -gt 0 -and $Approved.Count -eq 0) {
        $Table = $Grants | Sort-Object 'Blueprint principal', Resource, Permission | ConvertTo-AIGovMarkdownTable -Property 'Blueprint principal', 'App ID', 'Resource', 'Resource app ID', 'Type', 'Permission'
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No approved list is set. Review the grants, then add each approved one to AIGOV.ApprovedBlueprintPrincipalGrants as app ID|resource app ID|permission.'
        ) -Result ("$($Grants.Count) grant(s) on agent identity blueprint principals:`n`n$Table" + $UnreadText)
        return $null
    }

    # An entry with an app ID in the resource position must not match a resource that only has that ID as its name.
    $NameEntries = @($Approved | Where-Object { -not (($_ -split '\|')[1] -as [guid]) })
    $ByName = [System.Collections.Generic.List[object]]::new()
    $Findings = @(
        foreach ($Grant in $Grants) {
            if (Test-AIGovApproved -Value "$($Grant.'App ID')|$($Grant.'Resource app ID')|$($Grant.Permission)" -Approved $Approved) { continue }
            if (-not ($Grant.Resource -as [guid]) -and $Grant.Resource -notmatch '\|' -and
                (Test-AIGovApproved -Value "$($Grant.'App ID')|$($Grant.Resource)|$($Grant.Permission)" -Approved $NameEntries)) {
                $ByName.Add($Grant)
                continue
            }
            $Grant
        }
    )
    $NameWarning = if ($ByName.Count -gt 0) {
        "`n`n**Warning:** $($ByName.Count) grant(s) are approved by resource display name, which another app can copy. Replace the name with the resource app ID in AIGOV.ApprovedBlueprintPrincipalGrants.`n`n" +
        ($ByName | Sort-Object 'Blueprint principal', Resource, Permission | ConvertTo-AIGovMarkdownTable -Property 'App ID', 'Resource', 'Resource app ID', 'Permission')
    } else { '' }

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) of $($Grants.Count) grant(s) on agent identity blueprint principals that aren't approved."
            $Findings | Sort-Object 'Blueprint principal', Resource, Permission | ConvertTo-AIGovMarkdownTable -Property 'Blueprint principal', 'App ID', 'Resource', 'Resource app ID', 'Type', 'Permission'
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $NameWarning + $UnreadText) -Severity 'High'
        return $false
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read is a finding, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. All $($Grants.Count) grant(s) on $($Principals.Count) agent identity blueprint principal(s) are approved.$NameWarning"
    return $true
}
