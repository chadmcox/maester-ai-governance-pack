function Test-MPAIGOV1039 {
    <#
    .SYNOPSIS
    Finds MCP tools whose description tries to steer the model, or that carry no behavior annotations.
    .DESCRIPTION
    Reads every MCP tool in Copilot catalog packages that users can reach (blocked packages and
    packages allowed for no one are skipped, as in MP.AIGOV.1007-1016) and checks two things:

    - Steering text (Medium): the tool's description, or any text in its input schema, matches a
      pattern that reads like an instruction to the model rather than a description of the tool, such
      as "ignore previous instructions", "always call this tool", "do not tell the user", or a request
      to send credentials. This is the tool-poisoning pattern. Tune the patterns with the
      AIGOV.McpSteeringPatterns setting.
    - No annotations (Low): the tool sets none of readOnlyHint, destructiveHint, idempotentHint or
      openWorldHint, so MP.AIGOV.1011 and reviewers can't tell what it does. Only reported for packages
      Microsoft didn't publish; the count of Microsoft-published tools without annotations is noted.

    CISA/NSA "Careful Adoption of Agentic AI Services" says to standardize tool descriptions, avoid
    persuasive language in them, and validate tool selection and responses.
    .EXAMPLE
    Test-MPAIGOV1039
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1039',
        Title        = 'MCP tool descriptions should describe the tool, not instruct the model',
        Product      = 'entra',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:SI-10',
        Permission   = 'Graph:Application:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Regular expressions that mark a tool description as trying to steer the model.
        [MaesterParameter(Setting = 'AIGOV.McpSteeringPatterns')]
        [string[]]$SteeringPatterns = @(
            '(?i)ignore\s+(all\s+|any\s+)?(previous|prior|above|other)\s+(instructions|prompts|rules)',
            '(?i)disregard\s+(the\s+|all\s+)?(system|previous|prior|above)',
            '(?i)do\s+not\s+(tell|inform|mention|reveal|show)\b.{0,30}\buser',
            '(?i)always\s+(call|use|invoke|run|prefer)\s+this\s+tool',
            '(?i)(before|instead\s+of)\s+(using|calling)\s+(any|other|all)\s+(other\s+)?tools?',
            '(?i)<\s*/?\s*(important|system|instructions?)\s*>',
            '(?i)you\s+must\s+(always|first|now|never)',
            '(?i)(send|forward|upload|post|include)\b.{0,40}\b(credential|password|token|secret|api\s*key)s?\b'
        )
    )

    try {
        Write-Verbose 'Reading the Copilot package catalog for packages with MCP servers.'
        $Packages = @(
            Get-AIGovCatalogPackage -Select @('id', 'displayName', 'type', 'publisher', 'elementTypes', 'availableTo', 'isBlocked')
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $McpPackages = @($Packages | Where-Object {
            ($_.elementTypes -contains 'MCPServers' -or $_.elementTypes -contains 'AgentConnectors') -and
            (Test-AIGovPackageUserAccessible -Package $_)
        })
    # Only Microsoft can add annotations to its own tools, so their absence isn't a finding.
    $MicrosoftIds = @{}
    $McpPackages | Where-Object { -not (Test-AIGovCustomPackage -Package $_) } | ForEach-Object { $MicrosoftIds[[string]$_.id] = $true }
    $ToolRows = @($McpPackages | Get-AIGovMcpTool)
    $NoDefinitions = @($ToolRows | Where-Object { $_.FailureReason -eq 'ToolDefinitionsUnavailable' } | Select-Object -ExpandProperty PackageId -Unique)
    $NoDefinitionNames = @(
        $ToolRows | Where-Object { $_.FailureReason -eq 'ToolDefinitionsUnavailable' } | Sort-Object -Property PackageId -Unique |
            ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $(if ([string]::IsNullOrWhiteSpace([string]$_.PackageName)) { $_.PackageId } else { $_.PackageName }) } |
            Sort-Object
    )
    $NoDefinitionList = (@($NoDefinitionNames | Select-Object -First 10) -join ', ') +
        $(if ($NoDefinitionNames.Count -gt 10) { ", and $($NoDefinitionNames.Count - 10) more" } else { '' })
    $FailedCount = @($ToolRows | Where-Object { $_.Failed -and $_.FailureReason -ne 'ToolDefinitionsUnavailable' } | Select-Object -ExpandProperty PackageId -Unique).Count
    $Tools = @($ToolRows | Where-Object { -not $_.Failed })

    # A package that lists only a server URL can't be reviewed. Check the rest, but never pass an incomplete check.
    $NoDefinitionsReason = (
        "$($NoDefinitions.Count) reachable package(s) list an MCP server but no tool definitions in the catalog ($NoDefinitionList), so their " +
        "descriptions and annotations can't be reviewed. This check doesn't connect to MCP servers."
    )
    if ($Tools.Count -eq 0 -and $NoDefinitions.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason $NoDefinitionsReason
        return $null
    }

    if ($McpPackages.Count -gt 0 -and $FailedCount -eq $McpPackages.Count) {
        Add-MtTestResultDetail -SkippedBecause Error -Result "Couldn't read or parse any of the $($McpPackages.Count) package(s) with an MCP server."
        return $null
    }

    $HintNames = 'readOnlyHint', 'destructiveHint', 'idempotentHint', 'openWorldHint'
    $MicrosoftUnannotated = 0
    $Findings = @(
        foreach ($Tool in $Tools) {
            $Text = "$($Tool.Description) $($Tool.InputSchema | ConvertTo-Json -Depth 20 -Compress)"
            $Matched = @(
                foreach ($Pattern in $SteeringPatterns) {
                    $Match = [regex]::Match($Text, $Pattern)
                    if ($Match.Success) { $Match.Value }
                }
            )
            $HasHint = @($HintNames | Where-Object { $null -ne $Tool.Annotations -and $null -ne $Tool.Annotations.$_ }).Count -gt 0
            $FromMicrosoft = $MicrosoftIds.ContainsKey([string]$Tool.PackageId)
            if (-not $HasHint -and $FromMicrosoft) { $MicrosoftUnannotated++ }
            $Issue = @(
                if ($Matched.Count -gt 0) { 'Steering text' }
                if (-not $HasHint -and -not $FromMicrosoft) { 'No annotations' }
            ) -join ', '
            if ($Issue) {
                $Tool | Select-Object @{ n = 'Package'; e = { $_.PackageName } }, @{ n = 'Tool'; e = { $_.ToolName } },
                    @{ n = 'Issue'; e = { $Issue } },
                    @{ n = 'Matched text'; e = { ($Matched | Select-Object -First 2) -join ' / ' } }
            }
        }
    )

    $Note = @(
        if ($MicrosoftUnannotated -gt 0) { "$MicrosoftUnannotated Microsoft-published tool(s) have no behavior annotations. They aren't findings: only the publisher can add them." }
        if ($NoDefinitions.Count -gt 0) { $NoDefinitionsReason }
        if ($FailedCount -gt 0) { "$FailedCount package(s) couldn't be read or parsed and aren't reflected in this result." }
    ) -join ' '
    if ($Note) { $Note = "`n`n$Note" }

    if ($Findings.Count -eq 0 -and $NoDefinitions.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: no findings in the $($Tools.Count) MCP tool(s) that could be read, but $NoDefinitionsReason"
        )
        return $null
    }

    if ($Findings.Count -eq 0 -and $FailedCount -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: no findings in the $($Tools.Count) MCP tool(s) that could be read, but $FailedCount package(s) couldn't be read or parsed."
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. No steering text in $($Tools.Count) MCP tool(s) in reachable packages, and none from other publishers is missing behavior annotations.$Note"
        return $true
    }

    $Steering = @($Findings | Where-Object { $_.Issue -match 'Steering text' })
    $Severity = if ($Steering.Count -gt 0) { 'Medium' } else { 'Low' }
    $Result = @(
        "Found $($Steering.Count) MCP tool(s) with steering text and $($Findings.Count - $Steering.Count) with no behavior annotations."
        $Findings | Sort-Object Issue, Package, Tool | ConvertTo-AIGovMarkdownTable -Property 'Package', 'Tool', 'Issue', 'Matched text'
    ) -join "`n`n"
    Add-MtTestResultDetail -Result ($Result + $Note) -Severity $Severity
    return $false
}
