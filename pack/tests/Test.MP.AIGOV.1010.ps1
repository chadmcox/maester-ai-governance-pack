function Test-MPAIGOV1010 {
    <#
    .SYNOPSIS
    Finds MCP server endpoints hosted on a domain not on the configured allowlist.
    .DESCRIPTION
    The per-package detail call, GET /copilot/admin/catalog/packages/{id}, returns an
    elementDetails array. For packages whose list-level elementTypes includes 'MCPServers' or 'AgentConnectors', the
    elementDetails entry with elementType 'AgentConnectors' carries the MCP tool definitions: each
    element's definition field is a JSON string containing toolSource.remoteMcpServer.mcpServerUrl.
    This test checks the URL's host against a configurable allowlist (AIGOV.AllowedMcpHosts), matched as an
    exact host or any subdomain of an allowlisted suffix. The default allowlist covers common
    Microsoft domains only; live validation against the test tenant (2026-11-06) found 37 packages
    with an MCP server element, spanning 36 distinct third-party hosts (for example mcp.asana.com,
    mcp.factset.com, mcp.xero.com) and zero Microsoft-hosted ones -- so with the default allowlist
    this check currently flags all 37 in that tenant. That is the expected starting state, not a
    bug: the allowlist is meant to be curated per tenant as vendors are reviewed and approved, after
    which only genuinely new or unreviewed hosts should surface. An MCP server hosted somewhere
    outside the reviewed set is a supply-chain exposure that broader tool-review findings (like
    MP.AIGOV.1011) don't catch on their own. Reading this endpoint may require a Microsoft Agent 365
    license depending on tenant.
    .EXAMPLE
    Test-MPAIGOV1010
    .EXAMPLE
    Test-MPAIGOV1010 -AllowedHosts @('microsoft.com', 'asana.com', 'factset.com')
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1010',
        Title        = 'MCP server should be hosted on an allowlisted domain',
        Product      = 'entra',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:SA-9',
        Permission   = 'Graph:Application:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Host suffixes treated as trusted. An MCP server host matches if it equals an entry exactly
        # or is a subdomain of one. Defaults to common Microsoft domains only; set
        # AIGOV.AllowedMcpHosts to your reviewed/approved hosts as they are onboarded. Suffixes where
        # any customer can run a server (azurewebsites.net, windows.net, azure.com) are left out.
        [Parameter(Mandatory = $false)]
        [MaesterParameter(Setting = 'AIGOV.AllowedMcpHosts')]
        [string[]]$AllowedHosts = @(
            'microsoft.com', 'microsoftonline.com', 'dynamics.com', 'powerplatform.com',
            'powerapps.com', 'powerbi.com', 'office.com', 'office365.com', 'sharepoint.com',
            'msidentity.com', 'visualstudio.com', 'cloud.microsoft', 'mcp.ai.azure.com',
            'mcp.dev.azure.com'
        )
    )

    try {
        Write-Verbose 'Reading the Copilot package catalog for packages with MCP server elements.'
        $Packages = @(
            Get-AIGovCatalogPackage -Select @('id', 'displayName', 'elementTypes', 'availableTo', 'isBlocked')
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

    # 'AgentConnectors' too: some MCP-backed packages never list 'MCPServers' (found live 2026-11-10).
    # Elements without toolSource.remoteMcpServer are skipped when the definitions are read below.
    $AllMcpPackages = @($Packages | Where-Object { $_.elementTypes -contains 'MCPServers' -or $_.elementTypes -contains 'AgentConnectors' })
    # Only packages users can reach are in scope: blocked packages and packages available to no one
    # are skipped, and the count is reported so the totals still add up.
    $McpPackages = @($AllMcpPackages | Where-Object { Test-AIGovPackageUserAccessible -Package $_ })
    $UnreachableCount = $AllMcpPackages.Count - $McpPackages.Count
    $ScopeNote = if ($UnreachableCount -gt 0) { " $UnreachableCount blocked or allowed-for-no-one package(s) skipped." } else { '' }
    Write-Verbose "Found $($AllMcpPackages.Count) package(s) with an MCP server or agent connector element; $($McpPackages.Count) reachable by users."

    $NonAllowlisted = [System.Collections.Generic.List[pscustomobject]]::new()
    $FailedPackageCount = 0
    $UnreadReasons = [System.Collections.Generic.List[string]]::new()
    foreach ($Package in $McpPackages) {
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

                $McpServerUrl = $Parsed.toolSource.remoteMcpServer.mcpServerUrl
                if ([string]::IsNullOrWhiteSpace($McpServerUrl)) { continue }

                try {
                    $Uri = [uri]$McpServerUrl
                } catch {
                    Write-Verbose "Could not parse MCP server URL for package $PackageId."
                    $PackageHadParseFailure = $true
                    continue
                }

                $HostName = $Uri.Host
                $IsAllowed = $false
                foreach ($Allowed in $AllowedHosts) {
                    if ([string]::IsNullOrWhiteSpace($Allowed)) { continue }
                    if ($HostName -eq $Allowed -or $HostName.EndsWith(".$Allowed", [System.StringComparison]::OrdinalIgnoreCase)) {
                        $IsAllowed = $true
                        break
                    }
                }

                if (-not $IsAllowed) {
                    $NonAllowlisted.Add([pscustomobject]@{
                        PackageId   = $PackageId
                        DisplayName = [string]$Package.displayName
                        # Report scheme + host only, never the full URL -- same redaction as MP.AIGOV.1008.
                        SchemeHost  = "$($Uri.Scheme)://$($Uri.Authority)"
                    })
                }
            }
        }
        if ($PackageHadParseFailure -or -not $Recognised) {
            $FailedPackageCount++
            $UnreadReasons.Add($(if (-not $PackageHadParseFailure -and $UsesOpenApiConnector) { 'OpenApiConnector' } else { 'DefinitionUnreadable' }))
        }
    }

    if ($McpPackages.Count -gt 0 -and $FailedPackageCount -eq $McpPackages.Count -and $NonAllowlisted.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Error -Result (
            "Could not evaluate any of the $($McpPackages.Count) package(s) with an MCP server or agent connector element " +
            "-- no server definition could be read from any of them ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)). See verbose logs for details."
        )
        return $null
    }

    if ($NonAllowlisted.Count -eq 0) {
        $Result = "Well done. Every MCP server endpoint is hosted on an allowlisted domain " +
            "($($McpPackages.Count) package(s) with an MCP server or agent connector element that users can reach checked).$ScopeNote"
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

    $Result = "Found $($NonAllowlisted.Count) MCP server endpoint(s) hosted on a domain not on the configured allowlist."
    $Result += $ScopeNote
    if ($FailedPackageCount -gt 0) {
        $Result += " $FailedPackageCount package(s) could not be evaluated ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)) " +
            'and are not reflected below.'
    }
    $Result += "`n`n| Package ID | Display name | MCP server host |"
    $Result += "`n| --- | --- | --- |"
    foreach ($Item in $NonAllowlisted) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = [System.Net.WebUtility]::HtmlEncode($Name) -replace '\|', '&#124;'
        $Name = $Name -replace "`r?`n", ' '
        $SchemeHost = [System.Net.WebUtility]::HtmlEncode([string]$Item.SchemeHost) -replace '\|', '&#124;'
        $Result += "`n| $($Item.PackageId) | $Name | $SchemeHost |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
