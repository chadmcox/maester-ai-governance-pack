function Test-MPAIGOV1007 {
    <#
    .SYNOPSIS
    Finds custom or external (non-Microsoft-published) packages available or deployed tenant-wide.
    .DESCRIPTION
    A package is Microsoft-published when its `type` is 'microsoft' (the value Learn's packageType enum
    documents: microsoft, external, shared, custom) or 'firstParty' (the value observed on a test tenant
    on 2026-11-05). Any other type is custom or external. If `type` is missing, falls back to a short list
    of Microsoft publisher names. Both rules are in Test-AIGovCustomPackage. Office add-ins and tabs
    ("App"-kind packages, per Get-AIGovPackageKind) are out of scope and excluded
    before the custom/external check runs. Flags any remaining non-Microsoft-published package where
    availableTo indicates allowedForAll or deployedTo indicates acquiredForAll: a custom or external
    agent or tool should go through deliberate, scoped rollout, not everyone-by-default. Reading this
    endpoint may require a Microsoft Agent 365 license depending on tenant -- validated 2026-11-05
    against an F7-licensed test tenant where CopilotPackages.Read.All alone was sufficient.
    .EXAMPLE
    Test-MPAIGOV1007
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1007',
        Title        = 'Custom or external package is available or deployed tenant-wide',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'High',
        Control      = 'nist-800-53-r5:AC-6',
        Permission   = 'Graph:Scope:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.MicrosoftPublishers')]
        [string[]]$MicrosoftPublisher = @('Microsoft Corporation', 'Microsoft', 'Microsoft 365', 'Microsoft Copilot Studio')
    )

    try {
        Write-Verbose 'Reading the Copilot package catalog for tenant-wide custom or external packages.'
        $Packages = @(
            Get-AIGovCatalogPackage -Select @('id', 'displayName', 'type', 'publisher', 'availableTo', 'deployedTo', 'elementTypes', 'isBlocked')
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

    $TenantWideCustom = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($Package in $Packages) {
        # Apps (Office add-ins, tabs) are neither agents nor tools.
        if ((Get-AIGovPackageKind -ElementTypes $Package.elementTypes) -eq 'App') { continue }
        if (-not (Test-AIGovCustomPackage -Package $Package -MicrosoftPublisher $MicrosoftPublisher)) { continue }
        $Publisher = [string]$Package.publisher

        # A blocked package can't be used even if it's still marked available to everyone.
        if (-not (Test-AIGovPackageUserAccessible -Package $Package)) { continue }

        $IsTenantWide = ([string]$Package.availableTo -match '(?i)allowedForAll') -or
            ([string]$Package.deployedTo -match '(?i)acquiredForAll')
        if (-not $IsTenantWide) { continue }

        $TenantWideCustom.Add([pscustomobject]@{
            PackageId   = [string]$Package.id
            DisplayName = [string]$Package.displayName
            Publisher   = if ([string]::IsNullOrWhiteSpace($Publisher)) { '(blank)' } else { $Publisher }
        })
    }

    if ($TenantWideCustom.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            'Well done. No custom or external package is available or deployed tenant-wide.'
        )
        return $true
    }

    $Result = "Found $($TenantWideCustom.Count) custom or external package(s) available or deployed tenant-wide."
    $Result += "`n`n| Package ID | Display name | Publisher |"
    $Result += "`n| --- | --- | --- |"
    foreach ($Item in $TenantWideCustom) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $Name = ConvertTo-AIGovMarkdownCell -Text $Name
        $Result += "`n| $($Item.PackageId) | $Name | $(ConvertTo-AIGovMarkdownCell -Text $Item.Publisher) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'High'
    return $false
}
