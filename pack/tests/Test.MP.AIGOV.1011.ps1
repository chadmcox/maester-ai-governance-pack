function Test-MPAIGOV1011 {
    <#
    .SYNOPSIS
    Finds MCP tools with a destructive or open-world effect inside a package available or deployed
    tenant-wide.
    .DESCRIPTION
    Combines two independently-confirmed signals from the Copilot package catalog. The tenant-wide
    signal is the same one MP.AIGOV.1007 uses: availableTo indicating allowedForAll, or deployedTo
    indicating acquiredForAll. The tool-risk signal comes from the per-package detail call, GET
    /copilot/admin/catalog/packages/{id}: for packages whose elementTypes includes 'MCPServers' or 'AgentConnectors', the
    elementDetails entry with elementType 'AgentConnectors' carries
    toolSource.remoteMcpServer.mcpToolDescription.tools[], each with an annotations object
    (destructiveHint, openWorldHint, readOnlyHint, idempotentHint) -- confirmed live (2026-11-06)
    against the test tenant. A tool flagged destructiveHint=true can make an irreversible change; one
    flagged openWorldHint=true can interact with an open-ended, not-fully-enumerable set of external
    entities. The MCP schema treats a missing destructiveHint or openWorldHint as true, so a tool that
    doesn't declare readOnlyHint=true is cleared of each only when that hint is explicitly false. A
    tool with no annotations is reported for both. Either property, combined with the tool being reachable by everyone in the tenant by
    default, is a materially different risk than the same tool scoped to a reviewed pilot group.
    MP.AIGOV.1007 flags tenant-wide custom packages generally; this test narrows to the subset whose
    MCP tools themselves carry a documented high-impact annotation. Reading this endpoint may require
    a Microsoft Agent 365 license depending on tenant.
    .EXAMPLE
    Test-MPAIGOV1011
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1011',
        Title        = 'MCP tool with a destructive or open-world effect should not be in a tenant-wide package',
        Product      = 'entra',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6',
        Permission   = 'Graph:Application:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading the Copilot package catalog for tenant-wide packages with MCP server elements.'
        $Packages = @(
            Get-AIGovCatalogPackage -Select @('id', 'displayName', 'elementTypes', 'availableTo', 'deployedTo', 'isBlocked')
        )
    } catch {
        $ErrorRecord = $_
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    # A blocked package can't be used even if it's still marked available to everyone, so it's skipped.
    $TenantWideMcpPackages = @($Packages | Where-Object {
        # 'AgentConnectors' too: some MCP-backed packages never list 'MCPServers' (found live 2026-11-10).
        ($_.elementTypes -contains 'MCPServers' -or $_.elementTypes -contains 'AgentConnectors') -and
        (Test-AIGovPackageUserAccessible -Package $_) -and
        (([string]$_.availableTo -match '(?i)allowedForAll') -or ([string]$_.deployedTo -match '(?i)acquiredForAll'))
    })
    Write-Verbose "Found $($TenantWideMcpPackages.Count) tenant-wide package(s) with an MCP server or agent connector element."

    $RiskyTools = [System.Collections.Generic.List[pscustomobject]]::new()
    $FailedPackageCount = 0
    $UnreadReasons = [System.Collections.Generic.List[string]]::new()
    foreach ($Package in $TenantWideMcpPackages) {
        $PackageId = [string]$Package.id
        if ([string]::IsNullOrWhiteSpace($PackageId)) { continue }

        try {
            $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "copilot/admin/catalog/packages/$PackageId"
        } catch {
            Write-Verbose "Skipping package $PackageId after a detail-read error: $($_.Exception.Message)"
            $FailedPackageCount++
            $UnreadReasons.Add('DetailReadFailed')
            continue
        }

        $AgentConnectorDetails = @($Detail.elementDetails | Where-Object { $_.elementType -eq 'AgentConnectors' })
        $PackageHadParseFailure = $false
        $UsesOpenApiConnector = $false
        $UsesDynamicDiscovery = $false
        # Set once a definition has a shape this check understands.
        $Recognised = $false
        foreach ($ConnectorDetail in $AgentConnectorDetails) {
            foreach ($Element in @($ConnectorDetail.elements)) {
                if ([string]::IsNullOrWhiteSpace($Element.definition)) { continue }

                try {
                    $Parsed = $Element.definition | ConvertFrom-Json -ErrorAction Stop
                } catch {
                    Write-Verbose "Could not parse an AgentConnectors definition for package $PackageId`: $_"
                    $PackageHadParseFailure = $true
                    continue
                }

                # A connector with another kind of tool source isn't MCP. No tool source, or a declared MCP
                # server without one, means the definition couldn't be read.
                if ($null -ne $Parsed.toolSource -and ($null -ne $Parsed.toolSource.remoteMcpServer -or $Package.elementTypes -notcontains 'MCPServers')) {
                    $Recognised = $true
                }
                if ($null -ne $Parsed.toolSource.openApiConnector) { $UsesOpenApiConnector = $true }
                if ($null -ne $Parsed.toolSource.remoteMcpServer -and $null -eq $Parsed.toolSource.remoteMcpServer.mcpToolDescription.tools) {
                    # No mcpToolDescription at all is dynamic tool discovery: the host reads the tools at run time.
                    if ($null -eq $Parsed.toolSource.remoteMcpServer.mcpToolDescription) { $UsesDynamicDiscovery = $true }
                    else { $PackageHadParseFailure = $true }
                }

                $Tools = @($Parsed.toolSource.remoteMcpServer.mcpToolDescription.tools | Where-Object { $null -ne $_ })
                foreach ($Tool in $Tools) {
                    # Both hints default to true in the MCP schema. A tool that doesn't say it's read-only
                    # is cleared only by an explicit false; a missing hint never clears it.
                    $IsReadOnly = $Tool.annotations.readOnlyHint -eq $true
                    $DestructiveUnset = $null -eq $Tool.annotations.destructiveHint
                    $OpenWorldUnset = $null -eq $Tool.annotations.openWorldHint
                    $IsDestructive = $Tool.annotations.destructiveHint -eq $true -or ($DestructiveUnset -and -not $IsReadOnly)
                    $IsOpenWorld = $Tool.annotations.openWorldHint -eq $true -or ($OpenWorldUnset -and -not $IsReadOnly)
                    if (-not ($IsDestructive -or $IsOpenWorld)) { continue }

                    $Reasons = [System.Collections.Generic.List[string]]::new()
                    if ($IsDestructive) { $Reasons.Add($(if ($DestructiveUnset) { 'destructiveHint (not set)' } else { 'destructiveHint' })) }
                    if ($IsOpenWorld) { $Reasons.Add($(if ($OpenWorldUnset) { 'openWorldHint (not set)' } else { 'openWorldHint' })) }

                    $RiskyTools.Add([pscustomobject]@{
                        PackageId   = $PackageId
                        DisplayName = [string]$Package.displayName
                        ToolName    = [string]$Tool.name
                        Reasons     = ($Reasons -join ', ')
                    })
                }
            }
        }
        if ($PackageHadParseFailure -or $UsesDynamicDiscovery -or -not $Recognised) {
            $FailedPackageCount++
            $UnreadReasons.Add($(
                    if ($PackageHadParseFailure) { 'DefinitionUnreadable' }
                    elseif ($UsesDynamicDiscovery) { 'DynamicToolDiscovery' }
                    elseif ($UsesOpenApiConnector) { 'OpenApiConnector' }
                    else { 'DefinitionUnreadable' }
                ))
        }
    }

    if ($TenantWideMcpPackages.Count -gt 0 -and $FailedPackageCount -eq $TenantWideMcpPackages.Count -and $RiskyTools.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Error -Result (
            "Could not evaluate any of the $($TenantWideMcpPackages.Count) tenant-wide package(s) with an MCP or connector " +
            "server element -- no server definition could be read from any of them ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)). See verbose logs for details."
        )
        return $null
    }

    if ($RiskyTools.Count -eq 0) {
        $Result = "Well done. No MCP tool with a destructive or open-world effect was found in a tenant-wide " +
            "package ($($TenantWideMcpPackages.Count) tenant-wide package(s) with an MCP server or agent connector element checked)."
        if ($FailedPackageCount -gt 0) {
            # A check never passes on data it couldn't read.
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "Partial check: nothing was found in what could be read, but $FailedPackageCount package(s) could not be " +
                "evaluated ($(Get-AIGovUnreadSummary -Reason $UnreadReasons))."
            )
            return $null
        }
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    $Result = "Found $($RiskyTools.Count) MCP tool(s) with a destructive or open-world effect in a tenant-wide package."
    if ($FailedPackageCount -gt 0) {
        $Result += " $FailedPackageCount package(s) could not be evaluated ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)) " +
            'and are not reflected below.'
    }
    $Result += "`n`n| Package ID | Display name | Tool name | Annotation(s) |"
    $Result += "`n| --- | --- | --- | --- |"
    foreach ($Item in $RiskyTools) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = [System.Net.WebUtility]::HtmlEncode($Name) -replace '\|', '&#124;'
        $Name = $Name -replace "`r?`n", ' '
        $ToolName = [string]$Item.ToolName
        if ([string]::IsNullOrWhiteSpace($ToolName)) { $ToolName = '(unnamed)' }
        $ToolName = [System.Net.WebUtility]::HtmlEncode($ToolName) -replace '\|', '&#124;'
        $ToolName = $ToolName -replace "`r?`n", ' '
        $Result += "`n| $($Item.PackageId) | $Name | $ToolName | $($Item.Reasons) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'High'
    return $false
}
