function Test-MPAIGOV1059 {
    <#
    .SYNOPSIS
    Finds published Copilot Studio agents whose tools run on a connection the maker supplied.
    .DESCRIPTION
    Reads the Power Platform inventory through Azure Resource Graph. For each published agent it looks at
    properties.powerPlatformConnectors: an enabled connector operation with connectionProvider Maker runs
    with the maker's credentials for every user of the agent, so users can reach data and actions they
    could not reach themselves. Operations where the end user supplies the connection (connectionProvider
    'End user' in a live tenant; Microsoft's reference says User) pass. Per-operation fields are preview in the schema, and an agent with more than 200 connector
    operations shows a random 200. No Copilot Studio agents is a pass; an inventory that can't be read is
    a skip.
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
    $Findings = @(
        foreach ($Agent in $Published) {
            $MakerOperations = @(
                foreach ($Connector in @($Agent.connectors | Where-Object { $null -ne $_ })) {
                    foreach ($Operation in @($Connector.operations | Where-Object { $null -ne $_ })) {
                        if ($Operation.isEnabled -ne $false -and [string]$Operation.connectionProvider -eq 'Maker') {
                            [pscustomobject]@{ Connector = [string]$Connector.connectorId; Operation = [string]$Operation.operationId }
                        }
                    }
                }
            )
            if ($MakerOperations.Count -gt 0) {
                $Agent | Select-Object `
                    @{ n = 'Agent'; e = { $_.displayName } },
                    @{ n = 'Environment'; e = { $n = $EnvironmentNames[[string]$_.environmentId]; if ($n) { $n } else { $_.environmentId } } },
                    @{ n = 'Owner'; e = { $_.ownerId } },
                    @{ n = 'Connectors'; e = { ($MakerOperations.Connector | Sort-Object -Unique) -join ', ' } },
                    @{ n = 'Operations'; e = { $MakerOperations.Count } }
            }
        }
    )

    $Gaps = @($Inventory.CoverageGap | Where-Object { $_ })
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
        $Findings | Sort-Object Environment, Agent | ConvertTo-AIGovMarkdownTable -Property 'Agent', 'Environment', 'Owner', 'Connectors', 'Operations'
        'This is a review list, not proof of a misconfiguration: maker connections are sometimes intended, for example a shared service account.'
        $Gaps
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
