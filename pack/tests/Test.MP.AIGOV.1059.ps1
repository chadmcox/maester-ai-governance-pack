function Test-MPAIGOV1059 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents whose tools run on a connection the maker supplied.
    .DESCRIPTION
    Reads the Power Platform inventory through Azure Resource Graph. For each published agent it looks at
    properties.powerPlatformConnectors: an enabled connector operation on a maker connection runs with the
    maker's credentials for every user of the agent, so users can reach data and actions they could not
    reach themselves. An operation is listed when connectionIdSharedByMaker is set or connectionProvider is
    anything other than User or 'End user' (a live tenant returns 'End user'; Microsoft's reference says
    User and Maker). Per-operation fields are preview in the schema. An enabled operation with neither value,
    or an agent whose list is shorter than capabilitiesCounts (the inventory shows a random 200 of more than
    200), wasn't fully read, so a run with no findings is then skipped as a partial check. No Copilot Studio
    agents is a pass; an inventory that can't be read is a skip.
    .EXAMPLE
    Test-MPAIGOV1059
    .LINK
    https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory#connector-properties
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1059',
        Title        = 'Published Copilot Studio agents should not run connector operations on the maker''s credentials',
        Product      = 'azure',
        Feature      = 'connectors',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-6',
        Service      = 'Azure',
        Permission   = 'Graph:Role:AI Reader | Graph:Role:Global Reader',
        Tag          = ('AIGOV.IdentityOwnership', 'AIGOV.DataProtection'),
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $Inventory = Get-AIGovCopilotStudioAgent
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for the Power Platform inventory." -SkippedError $_
        return $null
    }
    if ($null -eq $Inventory) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (Get-AIGovPowerPlatformSkipMessage)
        return $null
    }

    $EnvironmentNames = @{}
    foreach ($Environment in $Inventory.Environments) { $EnvironmentNames[[string]$Environment.environmentId] = [string]$Environment.environmentName }

    $Published = @($Inventory.Agents | Where-Object { [string]$_.lastPublishedAt })
    $NoProvider = [System.Collections.Generic.List[object]]::new()
    $Capped = [System.Collections.Generic.List[object]]::new()
    $Findings = @(
        foreach ($Agent in $Published) {
            $Connectors = @($Agent.connectors | Where-Object { $null -ne $_ })
            $Listed = 0
            $Unknown = $false
            $MakerOperations = @(
                foreach ($Connector in $Connectors) {
                    foreach ($Operation in @($Connector.operations | Where-Object { $null -ne $_ })) {
                        $Listed++
                        if ($Operation.isEnabled -eq $false) { continue }
                        $Provider = [string]$Operation.connectionProvider
                        if ([string]$Operation.connectionIdSharedByMaker -or ($Provider -and $Provider -notin 'User', 'End user')) {
                            [pscustomobject]@{ Connector = [string]$Connector.connectorId; Operation = [string]$Operation.operationId
                                Provider = if ($Provider) { $Provider } else { '(none)' } }
                        } elseif (-not $Provider) { $Unknown = $true }
                    }
                }
            )
            if ($Unknown) { $NoProvider.Add($Agent) }

            # capabilitiesCounts is the number configured; fewer listed means some weren't read.
            $OperationCount = $Agent.capabilitiesCounts.distinctPowerPlatformConnectorsOperations
            $ConnectorCount = $Agent.capabilitiesCounts.distinctPowerPlatformConnectors
            if ($OperationCount -gt $Listed -or $ConnectorCount -gt $Connectors.Count -or ($null -eq $OperationCount -and $Listed -ge 200)) { $Capped.Add($Agent) }

            if ($MakerOperations.Count -gt 0) {
                $Agent | Select-Object `
                    @{ n = 'Agent'; e = { $_.displayName } },
                    @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
                    @{ n = 'Owner'; e = { $_.ownerId } },
                    @{ n = 'Connectors'; e = { ($MakerOperations.Connector | Sort-Object -Unique) -join ', ' } },
                    @{ n = 'Operations'; e = { $MakerOperations.Count } },
                    @{ n = 'Connection provider'; e = { ($MakerOperations.Provider | Sort-Object -Unique) -join ', ' } }
            }
        }
    )

    $Gaps = @(@(
            $Inventory.CoverageGap
            if ($NoProvider.Count -gt 0) { "The inventory gave no connection provider for an enabled operation of $($NoProvider.Count) published agent(s): $(@($NoProvider | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
            if ($Capped.Count -gt 0) { "The inventory didn't list every connector operation of $($Capped.Count) published agent(s): $(@($Capped | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_.displayName }) -join ', ')." }
        ) | Where-Object { $_ })
    if ($Findings.Count -eq 0 -and $Gaps.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason ((@('Partial check: nothing was found in what could be read, but not everything could be read.') + $Gaps) -join ' ')
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. None of the $($Published.Count) published Copilot Studio agent(s) run connector operations on a maker-supplied connection."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Published.Count) published Copilot Studio agent(s) with connector operations that run on the maker's connection."
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Connectors', 'Operations', 'Connection provider'
        'This is a review list, not proof of a misconfiguration: maker connections are sometimes intended, for example a shared service account.'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
