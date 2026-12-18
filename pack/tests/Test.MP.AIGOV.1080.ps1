function Test-MPAIGOV1080 {
    <#
    .SYNOPSIS
    Finds agent identities with broad Azure roles at subscription or management group scope.
    .DESCRIPTION
    Looks for Owner, Contributor, User Access Administrator and Role Based Access Control Administrator held by an
    agent identity or agent user:

    - Subscription scope: Azure Resource Graph (authorizationresources), for the subscriptions Maester can read.
    - Management group and root scope: Azure Resource Manager role assignments of each management group
      Maester can read.

    Needs Reader at the scopes to check. Only direct assignments are matched: a role held through a group isn't
    found (see MP.AIGOV.1079 for memberships). Eligible (PIM) assignments that aren't active aren't read, and
    custom roles aren't evaluated. If management groups can't be read, a run with no findings is skipped.
    .EXAMPLE
    Test-MPAIGOV1080
    .LINK
    https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/privileged
    .LINK
    https://learn.microsoft.com/azure/governance/resource-graph/samples/samples-by-category#azure-rbac
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1080',
        Title        = 'Agent identities should not hold broad Azure roles at subscription or management group scope',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'ServicePrincipal',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6(5)',
        Permission   = ('Graph:Scope:Application.Read.All', 'Graph:Scope:User.Read.All', 'Graph:Scope:AgentIdentity.Read.All', 'Azure:Role:Reader'),
        Service      = ('Graph', 'Azure'),
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Azure built-in role IDs published by Microsoft.
    $Roles = @{
        '8e3af657-a8ff-443c-a75c-2fe8c4bcb635' = 'Owner'
        'b24988ac-6180-42a0-ab88-20f7382dd24c' = 'Contributor'
        '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9' = 'User Access Administrator'
        'f58310d9-a9f6-439a-9e8d-f62e7b41a168' = 'Role Based Access Control Administrator'
    }

    try {
        $Agents = @{}
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' -Select @('id', 'displayName') |
            Where-Object { $_ -and $_.id } | ForEach-Object { $Agents[[string]$_.id] = [string]$_.displayName }
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users/microsoft.graph.agentUser' -Select @('id', 'displayName') |
            Where-Object { $_ -and $_.id } | ForEach-Object { $Agents[[string]$_.id] = [string]$_.displayName }
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent identities and agent users (403). Confirm the AgentIdentity.Read.All and User.Read.All permissions before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($Agents.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. There are no agent identities or agent users.'
        return $true
    }

    $RoleList = "'" + ($Roles.Keys -join "','") + "'"
    $Query = "authorizationresources " +
        "| where type =~ 'microsoft.authorization/roleassignments' " +
        "| extend principalId = tostring(properties.principalId), roleDefinitionId = tostring(properties.roleDefinitionId), scope = tostring(properties.scope) " +
        "| extend roleId = tostring(split(roleDefinitionId, '/')[-1]) " +
        "| where roleId in~ ($RoleList) " +
        "| where array_length(split(scope, '/')) == 3 and scope startswith '/subscriptions/' " +
        "| project id, principalId, roleId, scope " +
        "| order by id asc"

    try {
        $Assignments = @(Invoke-MtAzureResourceGraphRequest -Query $Query | Where-Object { $null -ne $_ })
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for role assignments." -SkippedError $_
        return $null
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    try {
        $Groups = Invoke-AIGovAzureList -RelativeUri '/providers/Microsoft.Management/managementGroups' -ApiVersion '2020-05-01'
        if ($null -eq $Groups) { $Unread.Add('management groups') }
        $GroupAssignments = @(
            foreach ($Group in @($Groups | Where-Object { $_.id })) {
                $Items = Invoke-AIGovAzureList -RelativeUri "$($Group.id)/providers/Microsoft.Authorization/roleAssignments" -ApiVersion '2022-04-01'
                if ($null -eq $Items) { $Unread.Add("role assignments of management group $($Group.name)"); continue }
                $Items | Where-Object { [string]$_.properties.scope -eq '/' -or [string]$_.properties.scope -like '/providers/Microsoft.Management/managementGroups/*' } |
                    Select-Object @{ n = 'principalId'; e = { [string]$_.properties.principalId } },
                        @{ n = 'roleId'; e = { ([string]$_.properties.roleDefinitionId -split '/')[-1] } },
                        @{ n = 'scope'; e = { [string]$_.properties.scope } }
            }
        )
    } catch {
        Write-Verbose "Couldn't read management group role assignments: $($_.Exception.Message)"
        $Unread.Add('management group role assignments')
    }

    $Findings = @(
        @($Assignments) + @($GroupAssignments) | Where-Object { $Agents.ContainsKey([string]$_.principalId) -and $Roles.ContainsKey([string]$_.roleId) } |
            Select-Object @{ n = 'Agent'; e = { $Agents[[string]$_.principalId] } }, @{ n = 'Role'; e = { $Roles[[string]$_.roleId] } },
                @{ n = 'Scope'; e = { [string]$_.scope } } | Sort-Object Agent, Role, Scope -Unique
    )

    $UnreadText = if ($Unread.Count -gt 0) {
        "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
    } else { '' }

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) broad Azure role assignment(s) held by agents. Replace each with a narrower role on the resources the agent uses."
            $Findings | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Role', 'Scope'
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $UnreadText) -Severity 'High'
        return $false
    }

    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read is a finding, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. No agent identity or agent user holds a broad Azure role at subscription or management group scope in what Maester can read ($($Agents.Count) agent(s) checked)."
    return $true
}
