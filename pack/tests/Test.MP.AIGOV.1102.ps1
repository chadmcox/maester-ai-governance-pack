function Test-MPAIGOV1102 {
    <#
    .SYNOPSIS
    Finds client apps that were granted access to call Copilot Studio agents through the MCP client or A2A client channel, and aren't on your approved list.
    .DESCRIPTION
    The MCP client and A2A client channels (preview) expose a published Copilot Studio agent to apps outside
    Copilot Studio: as a remote MCP server, or as an Agent2Agent (A2A) agent. A client app calls the agent on
    behalf of a signed-in user, with the delegated permission MCS.InvokeAsMCP or MCS.InvokeAsA2A of the API
    "Microsoft Copilot Studio Agent as MCP channel" (app ID 6f46e6ed-07bf-4616-80f0-47546850f654). Copilot
    Studio still checks that the user has access to the agent.

    The test reads the service principal of that API (v1.0 servicePrincipals, filtered on appId), then the
    delegated permission grants to it (v1.0 oauth2PermissionGrants, filtered on resourceId), and keeps the
    grants whose scope holds MCS.InvokeAsMCP or MCS.InvokeAsA2A. For each client app it reads the client
    service principal's app ID and name.

    A client app fails when its app ID matches no entry in AIGOV.ApprovedAgentProtocolClients (wildcards
    allowed). The result shows the protocols and whether an admin consented for all users or how many users
    consented for themselves. With no approved list, the test skips and lists the client apps, because it can't
    judge them.

    No service principal for the API means the channels were never opened in the tenant, so no client app can
    hold a grant to it: that's a pass, as is an API with no MCP or A2A grant. Skips as not authorized on a 403,
    and as a partial check when a client app can't be read and nothing else is found.
    .PARAMETER ApprovedClients
    App IDs of client apps allowed to call Copilot Studio agents through the MCP or A2A channel.
    .EXAMPLE
    Test-MPAIGOV1102
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/publication-channels-mcp-agent-to-agent
    .LINK
    https://learn.microsoft.com/graph/api/oauth2permissiongrant-list?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1102',
        Title        = 'Only approved client apps should call Copilot Studio agents through the MCP or A2A channel',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'ServicePrincipal',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-3',
        Permission   = ('Graph:Scope:Application.Read.All', 'Graph:Scope:Directory.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedAgentProtocolClients')]
        [string[]]$ApprovedClients = @()
    )

    # "Microsoft Copilot Studio Agent as MCP channel", the API behind both the MCP and the A2A channel (Learn).
    $ChannelAppId = '6f46e6ed-07bf-4616-80f0-47546850f654'
    $Protocols = @{ 'MCS.InvokeAsMCP' = 'MCP'; 'MCS.InvokeAsA2A' = 'A2A' }

    try {
        Write-Verbose 'Reading the Copilot Studio MCP and A2A channel API and its delegated grants.'
        $Apis = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals' -Filter "appId eq '$ChannelAppId'" -Select @('id', 'appId', 'displayName') |
                Where-Object { $_ -and $_.id }
        )
        $Grants = @(
            foreach ($Api in $Apis) {
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'oauth2PermissionGrants' -Filter "resourceId eq '$($Api.id)'" `
                    -Select @('clientId', 'consentType', 'principalId', 'scope') | Where-Object { $_ -and $_.clientId }
            }
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read service principals or delegated permission grants (403). Confirm Application.Read.All and Directory.Read.All before re-running this check."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($Apis.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. The Copilot Studio MCP and A2A channel API (app ID $ChannelAppId) has no service principal in this tenant, so no client app can call agents through these channels."
        )
        return $true
    }

    # One row per client app, with the protocols it can use and who consented.
    $ByClient = [ordered]@{}
    foreach ($Grant in $Grants) {
        $Found = @([string]$Grant.scope -split '\s+' | Where-Object { $Protocols.ContainsKey($_) } | ForEach-Object { $Protocols[$_] })
        if ($Found.Count -eq 0) { continue }
        $ClientId = [string]$Grant.clientId
        if (-not $ByClient.Contains($ClientId)) {
            $ByClient[$ClientId] = [pscustomobject]@{ Protocols = [System.Collections.Generic.HashSet[string]]::new(); AllUsers = $false; Users = [System.Collections.Generic.HashSet[string]]::new() }
        }
        foreach ($Protocol in $Found) { [void]$ByClient[$ClientId].Protocols.Add($Protocol) }
        if ([string]$Grant.consentType -eq 'AllPrincipals') { $ByClient[$ClientId].AllUsers = $true }
        elseif ([string]$Grant.principalId) { [void]$ByClient[$ClientId].Users.Add([string]$Grant.principalId) }
    }

    if ($ByClient.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No client app has been granted access to call Copilot Studio agents through the MCP or A2A channel.'
        return $true
    }

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Clients = @(
        foreach ($ClientId in $ByClient.Keys) {
            try {
                $Client = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$ClientId" -Select @('id', 'appId', 'displayName')
            } catch {
                Write-Verbose "Couldn't read client service principal ${ClientId}: $($_.Exception.Message)"
                $Client = $null
            }
            if (-not $Client -or -not [string]$Client.appId) {
                $Unread.Add($ClientId)
                continue
            }
            $Entry = $ByClient[$ClientId]
            [pscustomobject]@{
                'Client app' = [string]$Client.displayName
                'App ID'     = [string]$Client.appId
                'Protocols'  = (@($Entry.Protocols) | Sort-Object) -join ', '
                'Consent'    = @(
                    if ($Entry.AllUsers) { 'admin, for all users' }
                    if ($Entry.Users.Count -gt 0) { "$($Entry.Users.Count) user(s) for themselves" }
                ) -join '; '
            }
        }
    )
    $Columns = @('Client app', 'App ID', 'Protocols', 'Consent')
    $UnreadText = if ($Unread.Count -gt 0) {
        "Couldn't read the client app of $($Unread.Count) grant holder(s) (service principal object IDs: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', ')). They aren't reflected in this result."
    }

    $Approved = @($ApprovedClients | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($Approved.Count -eq 0 -and $Clients.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "No approved list is set, so $($Clients.Count) client app(s) that can call Copilot Studio agents through the MCP or A2A channel can't be judged. " +
            'Review each one, then add the app IDs you allow to AIGOV.ApprovedAgentProtocolClients.'
        ) -Result (@(
                "$($Clients.Count) client app(s) can call Copilot Studio agents through the MCP or A2A channel:"
                $Clients | Sort-Object 'Client app' | ConvertTo-AIGovMarkdownTable -Property $Columns
                if ($UnreadText) { $UnreadText }
            ) -join "`n`n")
        return $null
    }

    $Findings = @($Clients | Where-Object { -not (Test-AIGovApproved -Value $_.'App ID' -Approved $Approved) })
    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) of $($Clients.Count) client app(s) that can call Copilot Studio agents through the MCP or A2A channel and aren't in AIGOV.ApprovedAgentProtocolClients."
            $Findings | Sort-Object 'Client app' | ConvertTo-AIGovMarkdownTable -Property $Columns
            'Each one can send requests to your published agents on behalf of the users who signed in to it. Review it, then approve its app ID or revoke its grant in Microsoft Entra ID (Enterprise applications > the client app > Permissions).'
            if ($UnreadText) { $UnreadText }
        ) -join "`n`n"
        Add-MtTestResultDetail -Result $Result -Severity 'Medium'
        return $false
    }

    if ($Unread.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no unapproved client app was found in what could be read. $UnreadText"
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. All $($Clients.Count) client app(s) that can call Copilot Studio agents through the MCP or A2A channel are approved."
    return $true
}
