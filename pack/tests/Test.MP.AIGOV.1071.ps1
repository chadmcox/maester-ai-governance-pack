function Test-MPAIGOV1071 {
    <#
    .SYNOPSIS
    Finds blocked agent packages and disabled agent identities that still have access.
    .DESCRIPTION
    Retiring an agent should remove its access as well as switch it off. Two things are checked:

    - Catalog packages with isBlocked true that are still available to users (availableTo
      allowedForSome or allowedForAll) or deployed (deployedTo acquiredForSome or acquiredForAll). Low.
    - Disabled (accountEnabled false) agent identities, agent identity blueprint principals and agent
      users that still hold app role assignments, delegated permission grants (all consent types) or group
      and directory role memberships,
      and disabled blueprint principals whose blueprint still has an unexpired secret or certificate,
      or a federated identity credential. Medium.

    Memberships are transitive for agent identities and agent users, direct for blueprint principals.
    Only direct assignments and grants are read for agent identities and blueprint principals; for
    agent users, Graph also returns app roles from groups they're a direct member of. Inherited
    permissions aren't read. A source that can't be read is listed, and a run with no findings but an
    unread source is skipped, not passed.
    .EXAMPLE
    Test-MPAIGOV1071
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage
    .LINK
    https://learn.microsoft.com/graph/api/agentuser-list?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1071',
        Title        = 'Blocked or disabled agents should not keep access',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'ServicePrincipal',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Permission   = ('Graph:Application:CopilotPackages.Read.All', 'Graph:Application:Application.Read.All', 'Graph:Application:Directory.Read.All', 'Graph:Application:User.Read.All', 'Graph:Application:GroupMember.Read.All', 'Graph:Application:AgentIdentity.Read.All', 'Graph:Application:AgentIdentityBlueprintPrincipal.Read.All', 'Graph:Application:AgentIdentityBlueprint.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Errors = [System.Collections.Generic.List[object]]::new()
    $SourcesRead = 0
    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $Now = [datetime]::UtcNow

    # Blocked packages that are still available or deployed.
    try {
        $Packages = @(Get-AIGovCatalogPackage -Select @('id', 'displayName', 'isBlocked', 'availableTo', 'deployedTo'))
        $SourcesRead++
        foreach ($Package in $Packages) {
            if (-not $Package -or [string]$Package.isBlocked -ne 'true') { continue }
            $Held = @(
                if ([string]$Package.availableTo -in 'allowedForSome', 'allowedForAll') { "availableTo $($Package.availableTo)" }
                if ([string]$Package.deployedTo -in 'acquiredForSome', 'acquiredForAll') { "deployedTo $($Package.deployedTo)" }
            )
            if ($Held.Count -eq 0) { continue }
            $Findings.Add([pscustomobject]@{ Object = [string]$Package.displayName; Kind = 'Blocked package'; Severity = 'Low'; 'Still has' = $Held -join ', ' })
        }
    } catch {
        $Errors.Add($_)
        $Unread.Add('blocked packages')
    }

    # Disabled agent identities, blueprint principals and agent users.
    $Disabled = @(
        foreach ($Source in @(
                @{ Uri = 'servicePrincipals/microsoft.graph.agentIdentity'; Kind = 'Agent identity'; Select = 'id', 'displayName', 'appId', 'accountEnabled' }
                @{ Uri = 'servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal'; Kind = 'Blueprint principal'; Select = 'id', 'displayName', 'appId', 'accountEnabled' }
                # Agent users are users: they have no appId, and Graph rejects the whole request (400) if it's selected.
                @{ Uri = 'users/microsoft.graph.agentUser'; Kind = 'Agent user'; Select = 'id', 'displayName', 'accountEnabled' }
            )) {
            try {
                $Items = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri $Source.Uri -Select $Source.Select)
                $SourcesRead++
                $Items | Where-Object { $_ -and $_.id -and [string]$_.accountEnabled -eq 'false' } |
                    ForEach-Object { [pscustomobject]@{ Id = [string]$_.id; Name = [string]$_.displayName; AppId = [string]$_.appId; Kind = $Source.Kind } }
            } catch {
                $Errors.Add($_)
                $Unread.Add("$($Source.Kind.ToLowerInvariant()) list")
            }
        }
    )

    if ($SourcesRead -eq 0) {
        if (@($Errors | Where-Object { $_.Exception.Message -match '(?i)403|forbidden|authorization' }).Count -eq $Errors.Count) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $Errors[0]
        }
        return $null
    }

    # appId -> blueprint application, read only when a blueprint principal is disabled.
    $Blueprints = @{}
    if (@($Disabled | Where-Object { $_.Kind -eq 'Blueprint principal' }).Count -gt 0) {
        try {
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'applications/microsoft.graph.agentIdentityBlueprint' `
                -Select @('id', 'appId', 'passwordCredentials', 'keyCredentials') |
                Where-Object { $_ -and $_.appId } | ForEach-Object { $Blueprints[[string]$_.appId] = $_ }
        } catch {
            $Unread.Add('blueprint credentials')
        }
    }

    foreach ($Principal in $Disabled) {
        $Label = if ([string]::IsNullOrWhiteSpace($Principal.Name)) { $Principal.Id } else { "$($Principal.Name) ($($Principal.Id))" }
        $Held = [System.Collections.Generic.List[string]]::new()
        try {
            if ($Principal.Kind -eq 'Agent user') {
                $Assignments = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "users/$($Principal.Id)/appRoleAssignments" | Where-Object { $_ })
                # A user's own grants endpoint has no application permission, so filter the tenant list.
                $Grants = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'oauth2PermissionGrants' -Filter "principalId eq '$($Principal.Id)'" | Where-Object { $_ })
            } else {
                $Assignments = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Principal.Id)/appRoleAssignments" | Where-Object { $_ })
                $Grants = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Principal.Id)/oauth2PermissionGrants" | Where-Object { $_ })
            }
            if ($Assignments.Count -gt 0) { $Held.Add("$($Assignments.Count) app role assignment(s)") }
            if ($Grants.Count -gt 0) { $Held.Add("$($Grants.Count) delegated permission grant(s)") }
        } catch {
            Write-Verbose "Couldn't read access for $($Principal.Id): $($_.Exception.Message)"
            $Unread.Add("access of $Label")
        }

        $MemberUri = switch ($Principal.Kind) {
            'Agent identity' { "servicePrincipals/$($Principal.Id)/microsoft.graph.agentIdentity/transitiveMemberOf" }
            'Blueprint principal' { "servicePrincipals/$($Principal.Id)/microsoft.graph.agentIdentityBlueprintPrincipal/memberOf" }
            default { "users/$($Principal.Id)/transitiveMemberOf" }
        }
        try {
            $Memberships = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri $MemberUri |
                    Where-Object { $_ -and [string]$_.'@odata.type' -in '#microsoft.graph.group', '#microsoft.graph.directoryRole' })
            if ($Memberships.Count -gt 0) { $Held.Add("$($Memberships.Count) group or role membership(s)") }
        } catch {
            Write-Verbose "Couldn't read memberships for $($Principal.Id): $($_.Exception.Message)"
            $Unread.Add("memberships of $Label")
        }

        $Blueprint = if ($Principal.Kind -eq 'Blueprint principal') { $Blueprints[$Principal.AppId] }
        if ($Blueprint) {
            $Active = @(@($Blueprint.passwordCredentials) + @($Blueprint.keyCredentials) | Where-Object {
                    $_ -and ($null -eq $_.endDateTime -or (ConvertTo-AIGovUtcDate $_.endDateTime) -gt $Now)
                })
            if ($Active.Count -gt 0) { $Held.Add("$($Active.Count) unexpired secret(s) or certificate(s)") }
            try {
                $Federated = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "applications/$($Blueprint.id)/federatedIdentityCredentials" | Where-Object { $_ })
                if ($Federated.Count -gt 0) { $Held.Add("$($Federated.Count) federated credential(s)") }
            } catch {
                Write-Verbose "Couldn't read federated credentials for $($Blueprint.id): $($_.Exception.Message)"
                $Unread.Add("federated credentials of $Label")
            }
        }

        if ($Held.Count -gt 0) {
            $Findings.Add([pscustomobject]@{ Object = $Label; Kind = $Principal.Kind; Severity = 'Medium'; 'Still has' = $Held -join ', ' })
        }
    }

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) blocked or disabled agent object(s) that still have access. Remove the assignments, grants, memberships and credentials, or record why they stay."
            $Findings | Sort-Object @{ Expression = { if ($_.Severity -eq 'Medium') { 0 } else { 1 } } }, Kind, Object |
                ConvertTo-AIGovMarkdownTable -Property 'Object', 'Kind', 'Severity', 'Still has'
        ) -join "`n`n"
        $Severity = if ($Findings.Severity -contains 'Medium') { 'Medium' } else { 'Low' }
        Add-MtTestResultDetail -Result ($Result + $UnreadText) -Severity $Severity
        return $false
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read keeps access, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. No blocked package or disabled agent object keeps access ($($Disabled.Count) disabled agent object(s) checked)."
    return $true
}
