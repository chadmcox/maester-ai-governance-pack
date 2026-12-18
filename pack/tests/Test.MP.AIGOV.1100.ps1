function Test-MPAIGOV1100 {
    <#
    .SYNOPSIS
    Finds Copilot catalog packages classified as Unmanaged that are available or deployed tenant-wide.
    .DESCRIPTION
    Reads the Copilot package catalog (GET /copilot/admin/catalog/packages, v1.0, through
    Get-AIGovCatalogPackage, which also reads packages that contain only tools) with governanceMetadata.
    Microsoft documents governanceMetadata as the agentic classification of the agent, with the values
    PromptAgent, HostedAgent, WorkflowAgent, ManagedAgent, Unmanaged and AIApp. The Agent 365 registry
    describes unmanaged agents as created or managed outside Agent 365, without its risk protection and
    observability.

    A package fails when governanceMetadata is Unmanaged, users can reach it (not blocked and not
    allowedForNone, Test-AIGovPackageUserAccessible) and it is tenant-wide: availableTo is allowedForAll or
    deployedTo is acquiredForAll, the same rule MP.AIGOV.1007 and MP.AIGOV.1011 use. Every publisher type
    is checked, Microsoft's included.

    MP.AIGOV.1007 already fails every tenant-wide custom or external package. This test narrows to the
    tenant-wide packages that Agent 365 classifies as Unmanaged, so they can be dealt with first.

    The test skips when no package returns a classification. When nothing is found but a reachable
    tenant-wide agent or tool package returned no classification, it skips as a partial check.
    .EXAMPLE
    Test-MPAIGOV1100
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage
    .LINK
    https://learn.microsoft.com/microsoft-agent-365/admin/agent-registry-overview#agent-registry-summary
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1100',
        Title        = 'Unmanaged agent packages should not be available or deployed tenant-wide',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:CM-7',
        Permission   = 'Graph:Scope:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading the Copilot package catalog with the governance classification.'
        $Packages = @(
            Get-AIGovCatalogPackage -Select @('id', 'displayName', 'type', 'publisher', 'availableTo', 'deployedTo', 'elementTypes', 'isBlocked', 'governanceMetadata')
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($Packages.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. The Copilot package catalog returned no packages.'
        return $true
    }

    $Classified = @($Packages | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.governanceMetadata) })
    if ($Classified.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "None of the $($Packages.Count) packages returned a governanceMetadata classification. The property may not be available in this tenant or cloud yet."
        )
        return $null
    }

    $TenantWide = @($Packages | Where-Object {
            (Test-AIGovPackageUserAccessible -Package $_) -and
            (([string]$_.availableTo -match '(?i)allowedForAll') -or ([string]$_.deployedTo -match '(?i)acquiredForAll'))
        })
    $Findings = @($TenantWide | Where-Object { [string]$_.governanceMetadata -eq 'Unmanaged' })
    # Office add-ins and tabs aren't agents, so a missing classification on them isn't a gap.
    $Unjudged = @($TenantWide | Where-Object {
            [string]::IsNullOrWhiteSpace([string]$_.governanceMetadata) -and (Get-AIGovPackageKind -ElementTypes $_.elementTypes) -ne 'App'
        })
    $Note = @(if ($Unjudged.Count -gt 0) { "$($Unjudged.Count) tenant-wide agent or tool package(s) returned no classification and weren't judged." })

    if ($Findings.Count -eq 0) {
        if ($Unjudged.Count -gt 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no tenant-wide Unmanaged package was found, but $($Unjudged.Count) tenant-wide agent or tool package(s) returned no classification."
            return $null
        }
        $Result = if ($TenantWide.Count -eq 0) {
            'Well done. No package that users can reach is available or deployed tenant-wide.'
        } else {
            "Well done. None of the $($TenantWide.Count) tenant-wide package(s) that users can reach is classified as Unmanaged."
        }
        Add-MtTestResultDetail -Result $Result
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) package(s) classified as Unmanaged that are available or deployed to everyone. Agent 365 doesn't provide its risk protection and observability for unmanaged agents. Limit each one to a reviewed group, block it, or bring it under Agent 365 management."
        $Findings | Sort-Object displayName | Select-Object @{ n = 'Package ID'; e = { [string]$_.id } },
            @{ n = 'Display name'; e = { if ([string]::IsNullOrWhiteSpace([string]$_.displayName)) { '(unnamed)' } else { [string]$_.displayName } } },
            @{ n = 'Publisher'; e = { [string]$_.publisher } }, @{ n = 'Type'; e = { [string]$_.type } },
            @{ n = 'Available to'; e = { [string]$_.availableTo } }, @{ n = 'Deployed to'; e = { [string]$_.deployedTo } } |
            ConvertTo-AIGovMarkdownTable -Property @('Package ID', 'Display name', 'Publisher', 'Type', 'Available to', 'Deployed to')
        $Note
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
