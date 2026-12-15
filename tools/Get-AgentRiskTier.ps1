<#
.SYNOPSIS
Suggests a risk tier for each tenant-built agent, as input to a manual classification.
.DESCRIPTION
Information only: nothing passes or fails. Read-only: Graph GET calls and one Azure Resource Graph query (with
-LocalAgent, one advanced hunting query instead).

One object per tenant-built agent package, with these signals:
- Reach: not blocked, and available or deployed to everyone (package catalog).
- Autonomy: an MCP tool marked destructive or open-world (package detail), or generative orchestration (Power
  Platform inventory).
- Data: an MCP server in the package, or enabled connector operations, maker-provided credentials or web search
  (inventory; preview fields). Maker-provided credentials means connectionIdSharedByMaker is set or connectionProvider
  is anything other than 'User' or 'End user'. An enabled operation with neither value is listed in NotRead.

Tier (this pack's suggestion, not a Microsoft rating):
- High: Reach, and Data or a destructive or open-world tool. Generative orchestration alone doesn't make High.
- Medium: any one of Reach, Autonomy or Data.
- Low: none, and every signal was readable.
- Unknown: no signal found, but something couldn't be read (see NotRead).

The inventory is joined only on agent identity ID (package agentIdentityId = inventory entraAgentId), never by name.
Agent Builder agents have no identity ID, so their inventory signals are not read. An agent with no connector list in
the inventory is taken to use no connectors. Generative orchestration doesn't prove an agent acts on its own.

Needs: Microsoft.Graph.Authentication, and Maester with an Azure sign-in (Connect-Maester -Service Azure) for the
inventory. Delegated permission: CopilotPackages.Read.All; with -LocalAgent, ThreatHunting.Read.All. The Package
Management API needs a Microsoft Agent 365 license and is in the global cloud only.
.PARAMETER LocalAgent
Lists local AI agents on devices that Defender reports, with their auto-approve and trusted-process settings,
instead of the tiers. They don't join to catalog packages.
.EXAMPLE
./Get-AgentRiskTier.ps1 | Export-Csv -NoTypeInformation agent-risk.csv
.EXAMPLE
./Get-AgentRiskTier.ps1 -LocalAgent | Format-Table -AutoSize
.LINK
https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagedetail
.LINK
https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory
#>
[CmdletBinding()]
param(
    [switch]$LocalAgent
)

function Get-GraphPage([string]$Uri) {
    do {
        $Page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject
        $Page.value
        $Uri = $Page.'@odata.nextLink'
    } while ($Uri)
}

$Scope = if ($LocalAgent) { 'ThreatHunting.Read.All' } else { 'CopilotPackages.Read.All' }
if ((Get-MgContext).Scopes -notcontains $Scope) { Connect-MgGraph -Scopes $Scope -NoWelcome }

if ($LocalAgent) {
    $Query = @'
AgentsInfo
| where Platform == "LocalAgents"
| summarize arg_max(Timestamp, Name, LifecycleStatus, RawAgentInfo) by AgentId
| where LifecycleStatus !in~ ("Deleted", "Uninstalled")
| extend Meta = todynamic(RawAgentInfo).localAgentMetadata
| project AgentId, Agent = Name, Device = tostring(Meta.deviceName), AutoApprove = tostring(Meta.autoApprove),
    TrustedProcess = tostring(Meta.trustedProcess)
'@
    $Body = @{ Query = $Query; Timespan = 'P30D' } | ConvertTo-Json
    (Invoke-MgGraphRequest -Method POST -Uri 'https://graph.microsoft.com/v1.0/security/runHuntingQuery' -Body $Body -ContentType 'application/json' -OutputType PSObject).results |
        Select-Object AgentId, Agent, Device, AutoApprove, TrustedProcess
    return
}

$InventoryQuery = @'
PowerPlatformResources
| where type =~ 'microsoft.copilotstudio/agents'
| extend p = parse_json(properties)
| project id, entraAgentId = tostring(p.entraAgentId), orchestration = tostring(p.orchestration),
    connectors = p.powerPlatformConnectors, webSearch = tobool(p.isWebSearchEnabledForKnowledge)
| order by id asc
'@
$Inventory = @{}
try {
    Invoke-MtAzureResourceGraphRequest -Query $InventoryQuery -ErrorAction Stop |
        Where-Object { $_.entraAgentId } |
        ForEach-Object { $Inventory[[string]$_.entraAgentId] = $_ }
} catch {
    Write-Warning "Couldn't read the Power Platform inventory, so its signals are not read: $($_.Exception.Message)"
}

$Base = 'https://graph.microsoft.com/v1.0/copilot/admin/catalog/packages'
Get-GraphPage $Base |
    Where-Object { $_.type -notin 'firstParty', 'microsoft', 'thirdParty', 'external' } |
    ForEach-Object {
        $Package = $_
        $NotRead = [System.Collections.Generic.List[string]]::new()
        $Autonomy = [System.Collections.Generic.List[string]]::new()
        $Data = [System.Collections.Generic.List[string]]::new()

        $Detail = try { Invoke-MgGraphRequest -Method GET -Uri "$Base/$($Package.id)" -OutputType PSObject } catch { $NotRead.Add('package detail') }
        if ($Detail) {
            $Detail.elementDetails | Where-Object elementType -EQ 'AgentConnectors' | ForEach-Object { $_.elements } |
                Where-Object { $_.definition } | ForEach-Object {
                    try {
                        $Server = ($_.definition | ConvertFrom-Json -ErrorAction Stop).toolSource.remoteMcpServer
                    } catch { $NotRead.Add('MCP definition'); return }
                    if ($null -eq $Server) { return }
                    $Data.Add('MCP server')
                    if ($null -eq $Server.mcpToolDescription.tools) { $NotRead.Add('MCP tool list'); return }
                    $Server.mcpToolDescription.tools | ForEach-Object {
                        if ($_.annotations.destructiveHint -eq $true) { $Autonomy.Add('destructive tool') }
                        if ($_.annotations.openWorldHint -eq $true) { $Autonomy.Add('open-world tool') }
                    }
                }
        }

        $Agent = if ($Detail.agentIdentityId) { $Inventory[[string]$Detail.agentIdentityId] }
        if (-not $Agent) {
            $NotRead.Add('inventory')
        } else {
            if (-not $Agent.orchestration) { $NotRead.Add('orchestration') }
            elseif ($Agent.orchestration -eq 'Generative') { $Autonomy.Add('generative orchestration') }

            $Operations = @($Agent.connectors | ForEach-Object { $_.operations } | Where-Object { $_ -and $_.isEnabled -ne $false })
            if ($Operations.Count -gt 0 -or @($Agent.connectors | Where-Object { $_ -and -not $_.operations }).Count -gt 0) { $Data.Add('connectors') }
            # Same rule as MP.AIGOV.1059: a shared connection, or any provider other than the signed-in user.
            foreach ($Operation in $Operations) {
                $Provider = [string]$Operation.connectionProvider
                if ([string]$Operation.connectionIdSharedByMaker -or ($Provider -and $Provider -notin 'User', 'End user')) {
                    $Data.Add('maker credentials')
                } elseif (-not $Provider) { $NotRead.Add('connection provider') }
            }

            if ($null -eq $Agent.webSearch -or '' -eq [string]$Agent.webSearch) { $NotRead.Add('web search') }
            elseif ([System.Convert]::ToBoolean($Agent.webSearch)) { $Data.Add('web search') }
        }

        $Reach = -not $Package.isBlocked -and $Package.availableTo -ne 'allowedForNone' -and
            ($Package.availableTo -eq 'allowedForAll' -or $Package.deployedTo -eq 'acquiredForAll')

        $HighSignal = $Data.Count -or @($Autonomy | Where-Object { $_ -ne 'generative orchestration' }).Count
        $Tier = if ($Reach -and $HighSignal) { 'High' }
        elseif ($Reach -or $Autonomy.Count -or $Data.Count) { 'Medium' }
        elseif ($NotRead.Count) { 'Unknown' }
        else { 'Low' }

        $Package | Select-Object @{ n = 'PackageId'; e = { $_.id } },
            @{ n = 'DisplayName'; e = { $_.displayName } },
            @{ n = 'Type'; e = { $_.type } },
            @{ n = 'SuggestedTier'; e = { $Tier } },
            @{ n = 'ReachesEveryone'; e = { $Reach } },
            @{ n = 'Autonomy'; e = { ($Autonomy | Sort-Object -Unique) -join '; ' } },
            @{ n = 'Data'; e = { ($Data | Sort-Object -Unique) -join '; ' } },
            @{ n = 'NotRead'; e = { ($NotRead | Sort-Object -Unique) -join '; ' } }
    }
