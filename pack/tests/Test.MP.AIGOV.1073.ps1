function Test-MPAIGOV1073 {
    <#
    .SYNOPSIS
    Finds tenant-built agent and tool packages that changed, or were added, since you last approved them.
    .DESCRIPTION
    Reads the Copilot package catalog and compares each tenant-built agent or tool package that users can
    reach with the baseline you approved: version, elementTypes, availableTo and deployedTo. Packages
    from Microsoft or other vendors, Office apps, blocked packages and packages allowed for no one are
    left out. The catalog is read twice, once unfiltered (packages that contain an agent) and once
    filtered to tool element types, so packages that hold only MCP servers or skills are included.

    The baseline is the AIGOV.AgentPackageBaseline setting in maester-config.json: a list of
    { "PackageId", "Name", "Version", "ElementTypes", "AvailableTo", "DeployedTo" } entries. Name is only
    for your reading. With no baseline, the test skips and prints the current values as JSON so you can
    review the packages and paste the ones you approve.

    - Changed: a package in the baseline with a different value. (Medium)
    - New: a reachable package that isn't in the baseline. (Medium)
    - Baseline packages no longer reachable are counted for information only.

    This detects changes to these four values only. It doesn't compare instructions, knowledge sources,
    actions or the package file.
    .EXAMPLE
    Test-MPAIGOV1073
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1073',
        Title        = 'Tenant-built agent packages should match the baseline you approved',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:CM-3',
        Permission   = 'Graph:Scope:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Approved packages: objects with PackageId, Version, ElementTypes, AvailableTo and DeployedTo.
        [MaesterParameter(Setting = 'AIGOV.AgentPackageBaseline')]
        [object[]]$Baseline = @()
    )

    try {
        $Packages = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'copilot/admin/catalog/packages')
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $ToolReadFailed = $false
    try {
        $Packages += @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'copilot/admin/catalog/packages' `
                -Filter "elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')")
    } catch {
        Write-Verbose "Couldn't list tool packages: $($_.Exception.Message)"
        $ToolReadFailed = $true
    }
    $ToolNote = "Packages that contain only tools couldn't be listed and aren't reflected in this result."

    # Same shape for current and baseline values, so order and array-or-string don't count as a change.
    $JoinTypes = { param($Value) (@($Value) | ForEach-Object { "$_" -split ';' } | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Sort-Object) -join ';' }
    $Properties = 'Version', 'ElementTypes', 'AvailableTo', 'DeployedTo'

    $Seen = @{}
    $Current = @(
        foreach ($Package in $Packages) {
            if (-not $Package -or -not $Package.id -or $Seen.ContainsKey([string]$Package.id)) { continue }
            $Seen[[string]$Package.id] = $true
            if (-not (Test-AIGovTenantPackage -Package $Package)) { continue }
            if ((Get-AIGovPackageKind -ElementTypes $Package.elementTypes) -eq 'App') { continue }
            if (-not (Test-AIGovPackageUserAccessible -Package $Package)) { continue }
            [pscustomobject]@{
                PackageId    = [string]$Package.id
                Name         = [string]$Package.displayName
                Version      = [string]$Package.version
                ElementTypes = & $JoinTypes $Package.elementTypes
                AvailableTo  = [string]$Package.availableTo
                DeployedTo   = [string]$Package.deployedTo
            }
        }
    )

    $Entries = @($Baseline | Where-Object { $null -ne $_ })
    if ($Entries.Count -eq 0) {
        $Json = ConvertTo-Json -InputObject @($Current | Sort-Object Name, PackageId) -Depth 3
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No agent package baseline is set. Review the packages, then add the approved entries to AIGOV.AgentPackageBaseline in maester-config.json.'
        ) -Result ("$($Current.Count) reachable tenant-built agent or tool package(s). Current values:`n`n``````json`n$Json`n``````" +
            $(if ($ToolReadFailed) { "`n`n$ToolNote" } else { '' }))
        return $null
    }

    $Approved = @{}
    foreach ($Entry in $Entries) { $Approved[[string]$Entry.PackageId] = $Entry }

    $Drift = @(
        foreach ($Package in $Current) {
            $Entry = $Approved[$Package.PackageId]
            if (-not $Entry) {
                [pscustomobject]@{ Package = $Package.Name; 'Package ID' = $Package.PackageId; Status = 'New'; Change = 'Not in the baseline' }
                continue
            }
            $Changes = @(
                foreach ($Property in $Properties) {
                    $Was = if ($Property -eq 'ElementTypes') { & $JoinTypes $Entry.$Property } else { [string]$Entry.$Property }
                    if ($Was -ne $Package.$Property) {
                        # No quotes: the markdown cell helper would show them as HTML entities.
                        "$Property from $(if ($Was) { $Was } else { '(empty)' }) to $(if ($Package.$Property) { $Package.$Property } else { '(empty)' })"
                    }
                }
            )
            if ($Changes.Count -gt 0) {
                [pscustomobject]@{ Package = $Package.Name; 'Package ID' = $Package.PackageId; Status = 'Changed'; Change = $Changes -join ', ' }
            }
        }
    )

    $CurrentIds = @($Current | ForEach-Object PackageId)
    $Gone = @($Approved.Keys | Where-Object { $_ -notin $CurrentIds })
    $Notes = @(
        if ($Gone.Count -gt 0 -and -not $ToolReadFailed) { "$($Gone.Count) baseline package(s) are no longer reachable or present." }
        if ($ToolReadFailed) { $ToolNote }
    ) -join ' '
    if ($Notes) { $Notes = "`n`n$Notes" }

    if ($Drift.Count -gt 0) {
        $Result = @(
            "Found $($Drift.Count) tenant-built package(s) that changed or were added since the baseline was approved. Review each one before updating the baseline."
            $Drift | Sort-Object Status, Package | ConvertTo-AIGovMarkdownTable -Property 'Package', 'Package ID', 'Status', 'Change'
        ) -join "`n`n"
        Add-MtTestResultDetail -Result ($Result + $Notes) -Severity 'Medium'
        return $false
    }

    if ($ToolReadFailed) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: the $($Current.Count) package(s) that could be read match the baseline, but packages that contain only tools couldn't be listed."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. All $($Current.Count) reachable tenant-built package(s) match the approved baseline.$Notes"
    return $true
}
