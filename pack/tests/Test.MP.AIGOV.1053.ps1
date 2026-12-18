function Test-MPAIGOV1053 {
    <#
    .SYNOPSIS
    Checks the MCP servers that Microsoft Defender finds on agents: HTTPS, an allowlisted host, approval on published
    agents, and approval of local MCP servers on devices.
    .DESCRIPTION
    Runs an advanced hunting query through Microsoft Graph (Invoke-MtGraphSecurityQuery) against the
    AgentsInfo table, takes the latest record per agent, and expands its McpServers column and the local MCP
    servers in RawAgentInfo.localAgentMetadata.localMcps. That covers
    MCP servers MP.AIGOV.1008 and 1010 can't see because they aren't in the Copilot agent catalog: MCP
    servers configured in Copilot Studio agents, and in local agents such as GitHub Copilot CLI or Claude
    Code that Defender for Endpoint found on devices.

    An MCP server on an agent that isn't deleted, uninstalled or blocked fails when:

    - its endpoint uses plain HTTP instead of HTTPS;
    - its endpoint host isn't on the allowlist (an exact match or a subdomain of an entry);
    - it's on a published agent and runs its tools without asking (approvalModeKind always_allow); or
    - it's a local MCP server (a process that a local agent starts on the device) whose name or command
      matches no entry in AIGOV.ApprovedLocalMcpServers (wildcards allowed). The default list is empty, so
      every local MCP server is listed until you approve it. Local MCP servers have no endpoint, so the
      HTTPS, host and approval rules don't apply to them.

    A server on a published agent (other than a local agent) with no approvalModeKind can't be judged
    for approval. With no other finding, the test then skips as a partial check.

    MCP servers with no endpoint, such as Copilot Studio servers reached through a Power Platform
    connector, are only checked for approval. The report shows the scheme and host only, never the full URL,
    and for a local MCP server only the program name of its command, never its arguments.
    The table needs Microsoft Defender XDR with Microsoft Agent 365. Without it the test skips.
    .PARAMETER AllowedHosts
    Host suffixes treated as trusted, shared with MP.AIGOV.1010 (setting AIGOV.AllowedMcpHosts).
    .PARAMETER ApprovedLocalMcpServers
    Local MCP servers you've reviewed, matched against the server name or its command. Wildcards allowed.
    .EXAMPLE
    Test-MPAIGOV1053
    .LINK
    https://learn.microsoft.com/defender-xdr/advanced-hunting-agentsinfo-table
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/mcp-add-existing-server-to-agent
    .LINK
    https://learn.microsoft.com/defender-endpoint/discover-local-ai-agents
    #>
    [MaesterTest(
        Id             = 'MP.AIGOV.1053',
        Title          = 'MCP servers on agents found by Microsoft Defender should use HTTPS, trusted hosts and approval',
        Product        = 'entra',
        RelatedProduct = 'defender',
        Feature        = 'agent-identities',
        Area           = 'ai',
        ResourceType   = 'Agent',
        Severity       = 'Medium',
        Control        = 'nist-800-53-r5:SC-8',
        Permission     = 'Graph:Scope:ThreatHunting.Read.All',
        Service        = 'Graph',
        Tag            = 'AIGOV.DataProtection',
        Lifecycle      = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.AllowedMcpHosts')]
        [string[]]$AllowedHosts = @(
            'microsoft.com', 'microsoftonline.com', 'dynamics.com', 'powerplatform.com',
            'powerapps.com', 'powerbi.com', 'office.com', 'office365.com', 'sharepoint.com',
            'msidentity.com', 'visualstudio.com', 'cloud.microsoft', 'mcp.ai.azure.com',
            'mcp.dev.azure.com'
        ),

        [MaesterParameter(Setting = 'AIGOV.ApprovedLocalMcpServers')]
        [string[]]$ApprovedLocalMcpServers = @()
    )

    # McpServers and localMcps can hold JSON strings; todynamic(tostring()) parses them whether stored as text or objects.
    # Local MCP servers are only in RawAgentInfo.localAgentMetadata.localMcps (Discover local AI agents, Learn).
    $Query = @'
let Agents = AgentsInfo
| summarize arg_max(Timestamp, *) by AgentId
| extend AgentName_ = tostring(column_ifexists("AgentName", column_ifexists("Name", ""))),
    LifecycleStatus_ = tostring(column_ifexists("LifecycleStatus", "")),
    PublishedStatus_ = tostring(column_ifexists("PublishedStatus", "")),
    Mcp_ = todynamic(column_ifexists("McpServers", dynamic(null))),
    Raw_ = todynamic(column_ifexists("RawAgentInfo", dynamic(null)))
| where LifecycleStatus_ !in~ ("Deleted", "Uninstalled", "Blocked");
let Remote = Agents
| mv-expand Mcp = Mcp_
| extend Server = todynamic(tostring(Mcp))
| where isnotempty(tostring(Server.name))
| project AgentId, AgentName = AgentName_, Platform, PublishedStatus = PublishedStatus_, Origin = "Remote",
    McpName = tostring(Server.name), McpType = tostring(Server.type), Endpoint = tostring(Server.endpoint),
    Approval = tostring(Server.approvalModeKind);
let Local = Agents
| extend LocalMcp_ = todynamic(tostring(Raw_.localAgentMetadata.localMcps))
| mv-expand Mcp = LocalMcp_
| extend Server = todynamic(tostring(Mcp))
| where isnotempty(tostring(Server.name))
| project AgentId, AgentName = AgentName_, Platform, PublishedStatus = PublishedStatus_, Origin = "Local",
    McpName = tostring(Server.name), McpType = tostring(Server.transportType), Endpoint = tostring(Server.commandName),
    Approval = "";
Remote
| union Local
'@

    try {
        Write-Verbose 'Querying AgentsInfo MCP servers.'
        $Servers = @(Invoke-MtGraphSecurityQuery -Query $Query -Timespan 'P30D' | Where-Object { $null -ne $_ })
    } catch {
        $Message = [string]$_.Exception.Message
        if ($Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't run the advanced hunting query (403). Confirm the ThreatHunting.Read.All permission before re-running this check."
            )
        } elseif ($Message -match '(?i)failed to resolve table' -and $Message -match "['""]AgentsInfo['""]") {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "The AgentsInfo advanced hunting table isn't available in this tenant. It needs Microsoft Defender XDR with Microsoft Agent 365."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($Servers.Count -eq 0) {
        # No row can mean no MCP server, no agent discovery, or no McpServers column.
        $ProbeQuery = @'
AgentsInfo
| summarize arg_max(Timestamp, *) by AgentId
| extend HasColumn_ = tostring(column_ifexists("McpServers", "column missing")) != "column missing"
| summarize Agents = count(), LocalAgents = countif(Platform == "LocalAgents"), WithColumn = countif(HasColumn_)
'@
        try {
            $Probe = @(Invoke-MtGraphSecurityQuery -Query $ProbeQuery -Timespan 'P30D' | Where-Object { $null -ne $_ }) | Select-Object -First 1
        } catch {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
            return $null
        }
        if ([int]$Probe.Agents -eq 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                'AgentsInfo has no agent record from the last 30 days, so no MCP server could be checked. Agent discovery may not be ' +
                'set up in Microsoft Defender.'
            )
            return $null
        }
        if ([int]$Probe.WithColumn -eq 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "The AgentsInfo table in this tenant has no McpServers column, so MCP servers couldn't be checked."
            )
            return $null
        }
        Add-MtTestResultDetail -Result (
            "Defender reports no MCP servers on agents that are in use. AgentsInfo has $([int]$Probe.Agents) agent(s), " +
            "$([int]$Probe.LocalAgents) of them local."
        )
        return $true
    }

    $ApprovedLocalMcpServers = @($ApprovedLocalMcpServers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $Checked = @(
        $Servers | Select-Object @{ n = 'Agent'; e = { [string]$_.AgentName } }, Platform, PublishedStatus,
            @{ n = 'MCP server'; e = { [string]$_.McpName } },
            @{ n = 'Local'; e = { [string]$_.Origin -eq 'Local' } },
            @{ n = 'Command'; e = { if ([string]$_.Origin -eq 'Local') { [string]$_.Endpoint } else { '' } } },
            @{ n = 'Uri'; e = { $Endpoint = [string]$_.Endpoint; if ([string]$_.Origin -ne 'Local' -and $Endpoint -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { try { [uri]$Endpoint } catch { $null } } } },
            @{ n = 'NoScheme'; e = { [string]$_.Origin -ne 'Local' -and [string]$_.Endpoint -and [string]$_.McpType -ne 'stdio' -and [string]$_.Endpoint -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*://' } },
            Approval |
            Select-Object Agent, Platform, 'MCP server', NoScheme,
                @{ n = 'Endpoint or command'; e = {
                        if ($_.Local) {
                            # Only the program name: arguments can hold paths, tokens or keys.
                            $Program = if ($_.Command -match '^\s*(?:"(?<p>[^"]*)"|''(?<p>[^'']*)''|(?<p>\S+))') { $Matches['p'] } else { '' }
                            $Leaf = @($Program -split '[\\/]' | Where-Object { $_ })
                            if ($Leaf.Count -gt 0) { "(local) $($Leaf[-1])" } else { '(local)' }
                        } elseif ($_.Uri) { "$($_.Uri.Scheme)://$($_.Uri.Authority)" } elseif ($_.NoScheme) { '(no scheme)' } else { '(none)' }
                    }
                },
                @{ n = 'Reason'; e = {
                        if ($_.Local) {
                            $Name = [string]$_.'MCP server'
                            $Command = [string]$_.Command
                            if (-not @($ApprovedLocalMcpServers | Where-Object { $Name -like $_ -or ($Command -and $Command -like $_) })) { 'local MCP server not on the approved list' }
                        } else {
                            $HostName = if ($_.Uri) { $_.Uri.Host }
                            @(
                                if ($_.Uri -and $_.Uri.Scheme -eq 'http') { 'plain HTTP' }
                                if ($HostName -and -not @($AllowedHosts | Where-Object { $_ -and ($HostName -eq $_ -or $HostName.EndsWith(".$_", [System.StringComparison]::OrdinalIgnoreCase)) })) { 'host not on the allowlist' }
                                if ([string]$_.PublishedStatus -eq 'Published' -and [string]$_.Approval -eq 'always_allow') { 'runs tools without asking on a published agent' }
                            ) -join '; '
                        }
                    }
                }
    )
    $Findings = @($Checked | Where-Object Reason)
    # The approval rule applies to published agents. Local agents don't report an approval mode.
    $NoApproval = @($Servers | Where-Object {
            [string]$_.Origin -ne 'Local' -and [string]$_.PublishedStatus -eq 'Published' -and [string]$_.Platform -ne 'LocalAgents' -and
            [string]::IsNullOrWhiteSpace([string]$_.Approval)
        }).Count
    # An endpoint without a scheme can't be judged for HTTPS or host.
    $NoScheme = @($Checked | Where-Object NoScheme).Count
    $Note = @(
        if ($NoApproval -gt 0) { "$NoApproval MCP server(s) on published agents have no approvalModeKind value, so approval couldn't be checked for them." }
        if ($NoScheme -gt 0) { "$NoScheme MCP server endpoint(s) have no URL scheme, so HTTPS and the host couldn't be checked for them." }
    ) -join ' '

    if ($Findings.Count -eq 0 -and $Note) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ("Partial check: no rule was broken in what was reported. $Note")
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Checked.Count) MCP server(s) Defender found on agents in use meet the rules."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) MCP server(s) on agents in use that break an MCP rule."
        $Findings | Sort-Object Agent, 'MCP server' | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Platform', 'MCP server', 'Endpoint or command', 'Reason'
        if (@($Findings | Where-Object { $_.Reason -eq 'local MCP server not on the approved list' }).Count -gt 0) {
            'Review each local MCP server: it runs as a program on the device with the rights of the account. Add the ones you approve to AIGOV.ApprovedLocalMcpServers (server name or command, wildcards allowed), and remove the rest from the agent configuration.'
        }
        if ($Note) { $Note }
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
