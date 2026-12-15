function Get-AIGovCopilotStudioAgent {
    <#
    .SYNOPSIS
    Returns Copilot Studio agents and Power Platform environments from the Power Platform inventory, read through Azure Resource Graph.
    .DESCRIPTION
    Reads the PowerPlatformResources table (types microsoft.copilotstudio/agents and
    microsoft.powerplatform/environments). Azure Resource Graph is used because the Power Platform
    inventory API supports delegated user sign-in only and returns 403 for service principals.

    Returns $null when no environment comes back: every tenant has at least the default environment, so
    that means the identity can't see the table, and callers should skip instead of passing on an empty
    inventory. Query errors are left to the caller.

    Both queries keep id and order by it: Resource Graph returns a skip token for results over 1,000
    rows only when id is projected, and a unique sort column keeps the pages stable.

    The inventory describes the published version of each agent, refreshes within about 20 minutes, and
    leaves out V1 (Power Virtual Agents) agents. Several agent fields are preview in the schema.
    .EXAMPLE
    $Inventory = Get-AIGovCopilotStudioAgent
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $EnvironmentQuery = @'
PowerPlatformResources
| where type =~ 'microsoft.powerplatform/environments'
| extend p = parse_json(properties)
| project id, environmentId = name, environmentName = tostring(p.displayName), environmentType = tostring(p.environmentType),
    isManaged = tobool(p.isManaged), environmentGroup = tostring(p.environmentGroup), environmentGroupId = tostring(p.environmentGroupId)
| order by id asc
'@
    $Environments = @(Invoke-MtAzureResourceGraphRequest -Query $EnvironmentQuery | Where-Object { $null -ne $_ })
    if ($Environments.Count -eq 0) { return $null }

    $AgentQuery = @'
PowerPlatformResources
| where type =~ 'microsoft.copilotstudio/agents'
| extend p = parse_json(properties)
| project id, agentId = name, displayName = tostring(p.displayName), environmentId = tostring(p.environmentId),
    ownerId = tostring(p.ownerId), createdIn = tostring(p.createdIn), authentication = tostring(p.authentication),
    lastPublishedAt = tostring(p.lastPublishedAt), channels = p.channels,
    entireTenant = tobool(p.sharedWithViewers.entireTenant), connectors = p.powerPlatformConnectors,
    isQuarantined = tobool(p.isQuarantined), managedSolution = tobool(p.isManaged),
    webSearchKnowledge = tobool(p.isWebSearchEnabledForKnowledge), entraAgentId = tostring(p.entraAgentId)
| order by id asc
'@
    $Agents = @(Invoke-MtAzureResourceGraphRequest -Query $AgentQuery | Where-Object { $null -ne $_ })

    [pscustomobject]@{
        Agents       = $Agents
        Environments = $Environments
    }
}
