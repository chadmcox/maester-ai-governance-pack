function Test-MPAIGOV1008 {
    <#
    .SYNOPSIS
    Finds MCP server endpoints reachable over plain http:// instead of https://.
    .DESCRIPTION
    The per-package detail call, GET /copilot/admin/catalog/packages/{id}, returns an
    elementDetails array. For packages whose list-level elementTypes includes 'MCPServers' or 'AgentConnectors', the
    elementDetails entry with elementType 'AgentConnectors' carries the MCP tool definitions: each
    element's definition field is a JSON string containing toolSource.remoteMcpServer.mcpServerUrl.
    Confirmed live (2026-11-06) against the test tenant: all 37 MCPServers-tagged packages exposed
    exactly this shape, and every observed mcpServerUrl in that tenant was https -- so this check
    correctly reported zero findings there, which is the expected negative case, not evidence the
    check doesn't work. An agent calling an MCP server over plain HTTP sends tool-call arguments and
    results -- which may include sensitive data pulled into the conversation -- without transport
    encryption. Reading this endpoint may require a Microsoft Agent 365 license depending on tenant.
    .EXAMPLE
    Test-MPAIGOV1008
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1008',
        Title        = 'MCP server endpoint should not be reachable over plain HTTP',
        Product      = 'entra',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:SC-8',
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

    $InsecureUrls = [System.Collections.Generic.List[pscustomobject]]::new()
    $FailedPackageCount = 0
    $UnreadReasons = [System.Collections.Generic.List[string]]::new()
    $ParsedUrlCount = 0
    foreach ($Package in $McpPackages) {
        $PackageId = [string]$Package.id
        if ([string]::IsNullOrWhiteSpace($PackageId)) { continue }

        try {
            $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "copilot/admin/catalog/packages/$PackageId"
        } catch {
            # One package's detail call failing should not fail every other package already evaluated,
            # but it must be counted so a silent gap in coverage is never reported as a clean pass.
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

                $Uri = $null
                if (-not [uri]::TryCreate([string]$McpServerUrl, [System.UriKind]::Absolute, [ref]$Uri)) {
                    Write-Verbose "Could not parse MCP server URL for package $PackageId."
                    $PackageHadParseFailure = $true
                    continue
                }
                $ParsedUrlCount++

                # ws:// is unencrypted like http://.
                if ($Uri.Scheme -in @('http', 'ws')) {
                    $InsecureUrls.Add([pscustomobject]@{
                        PackageId   = $PackageId
                        DisplayName = [string]$Package.displayName
                        # Report scheme + host only: the full URL (path/query/fragment/userinfo)
                        # is never surfaced, since it may carry tenant- or tool-specific identifiers.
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

    if ($McpPackages.Count -gt 0 -and $FailedPackageCount -eq $McpPackages.Count -and $InsecureUrls.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Error -Result (
            "Could not evaluate any of the $($McpPackages.Count) package(s) with an MCP server or agent connector element " +
            "-- no server definition could be read from any of them ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)). See verbose logs for details."
        )
        return $null
    }

    # The URL comes from the package definition JSON, whose shape isn't documented. If packages that
    # declare an MCP server exist but no URL could be read from any of them, the shape has changed,
    # and a pass would mean nothing.
    $DeclaredMcpCount = @($McpPackages | Where-Object { $_.elementTypes -contains 'MCPServers' }).Count
    if ($InsecureUrls.Count -eq 0 -and $ParsedUrlCount -eq 0 -and $DeclaredMcpCount -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "$DeclaredMcpCount package(s) list an MCP server, but no MCP server URL could be read from any package " +
            'definition. The definition shape may have changed, so this check could not measure anything.' +
            $(if ($FailedPackageCount -gt 0) { " Not evaluated: $(Get-AIGovUnreadSummary -Reason $UnreadReasons)." })
        )
        return $null
    }

    if ($InsecureUrls.Count -eq 0 -and $FailedPackageCount -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: no plain HTTP MCP endpoint was found, but $FailedPackageCount of $($McpPackages.Count) " +
            "package(s) couldn't be evaluated ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)).$ScopeNote"
        )
        return $null
    }

    if ($InsecureUrls.Count -eq 0) {
        $Result = "Well done. No MCP server endpoint is reachable over plain HTTP or ws " +
            "($ParsedUrlCount MCP server URL(s) in $($McpPackages.Count) package(s) with an MCP server or agent connector element that users can reach checked).$ScopeNote"
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    $Result = "Found $($InsecureUrls.Count) MCP server endpoint(s) reachable over plain HTTP or ws."
    $Result += $ScopeNote
    if ($FailedPackageCount -gt 0) {
        $Result += " $FailedPackageCount package(s) could not be evaluated ($(Get-AIGovUnreadSummary -Reason $UnreadReasons)) " +
            'and are not reflected below.'
    }
    $Result += "`n`n| Package ID | Display name | MCP server host |"
    $Result += "`n| --- | --- | --- |"
    foreach ($Item in $InsecureUrls) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = [System.Net.WebUtility]::HtmlEncode($Name) -replace '\|', '&#124;'
        $Name = $Name -replace "`r?`n", ' '
        $SchemeHost = [System.Net.WebUtility]::HtmlEncode([string]$Item.SchemeHost) -replace '\|', '&#124;'
        $Result += "`n| $($Item.PackageId) | $Name | $SchemeHost |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'High'
    return $false
}
