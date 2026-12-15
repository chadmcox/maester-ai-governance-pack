function Test-MPAIGOV1006 {
    <#
    .SYNOPSIS
    Finds agents built in this tenant with an empty or placeholder display name or description.
    .DESCRIPTION
    An agent or tool with no real description, or an obvious placeholder name (test, demo, copy, draft,
    untitled, and similar), gives reviewers nothing to judge its purpose by. A name is flagged by the pack's
    unclear-name rule (Test-AIGovUnclearName) or AIGOV.PlaceholderNamePatterns; a description when both the
    short and long text are under 20 characters or repeat the name (Test-AIGovPoorDescription). Only packages built in this tenant are
    checked (Test-AIGovTenantPackage): Microsoft's and third-party vendors' names and descriptions are
    theirs to fix, and flagging them filled a live tenant's results with catalog entries it couldn't change. Reading this endpoint may require
    a Microsoft Agent 365 license depending on tenant -- validated 2026-11-05 against an F7-licensed
    test tenant where CopilotPackages.Read.All alone was sufficient.
    .EXAMPLE
    Test-MPAIGOV1006
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1006',
        Title        = 'Agent display name or description is empty or a placeholder value',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Info',
        Permission   = 'Graph:Scope:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Patterns treated as placeholder names, matched case-insensitively against the whole display name.
        [MaesterParameter(Setting = 'AIGOV.PlaceholderNamePatterns')]
        [string[]] $PlaceholderNamePattern = @('^test', '^demo', 'copy of', '^draft', '^untitled', '^new agent$', '^my agent$')
    )

    try {
        Write-Verbose 'Reading the Copilot package catalog for empty or placeholder names and descriptions.'
        $Packages = @(Get-AIGovCatalogPackage -Select @('id', 'displayName', 'type', 'publisher', 'shortDescription', 'longDescription'))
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

    $NamePattern = ($PlaceholderNamePattern -join '|')

    $Unclear = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($Package in @($Packages | Where-Object { $_ -and (Test-AIGovTenantPackage -Package $_) })) {
        $DisplayName = [string]$Package.displayName
        $ShortDescription = [string]$Package.shortDescription
        $LongDescription = [string]$Package.longDescription
        $Reasons = [System.Collections.Generic.List[string]]::new()

        if ([string]::IsNullOrWhiteSpace($DisplayName)) {
            $Reasons.Add('Empty display name.')
        } elseif (($NamePattern -and $DisplayName -match "(?i)($NamePattern)") -or (Test-AIGovUnclearName -Name $DisplayName)) {
            $Reasons.Add('Display name looks like a placeholder.')
        }
        if ([string]::IsNullOrWhiteSpace($ShortDescription) -and [string]::IsNullOrWhiteSpace($LongDescription)) {
            $Reasons.Add('Empty description.')
        } elseif ((Test-AIGovPoorDescription -Description $ShortDescription -Name $DisplayName) -and
            (Test-AIGovPoorDescription -Description $LongDescription -Name $DisplayName)) {
            $Reasons.Add('Description is under 20 characters or repeats the name.')
        }

        if ($Reasons.Count -gt 0) {
            $Unclear.Add([pscustomobject]@{
                PackageId   = [string]$Package.id
                DisplayName = $DisplayName
                Reason      = ($Reasons -join ' ')
            })
        }
    }

    if ($Unclear.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            'Well done. Every agent built in this tenant has a clear display name and a description.'
        )
        return $true
    }

    $Result = "Found $($Unclear.Count) agent(s) built in this tenant with an empty or placeholder display name or description."
    $Result += "`n`n| Package ID | Display name | Reason |"
    $Result += "`n| --- | --- | --- |"
    foreach ($Item in $Unclear) {
        $Name = [string]$Item.DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(empty)' }
        $Name = ConvertTo-AIGovMarkdownCell -Text $Name
        $Result += "`n| $($Item.PackageId) | $Name | $($Item.Reason) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Info'
    return $false
}
