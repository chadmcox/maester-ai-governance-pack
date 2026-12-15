function Test-MPAIGOV1002 {
    <#
    .SYNOPSIS
    Finds blocked packages with an open pending install or consent request.
    .DESCRIPTION
    A package the tenant has blocked (isBlocked) should have no live path to installation. A pending
    request against it means a user can still be waiting on, or an admin
    can still approve, an install the tenant already decided to block. Reading this endpoint may
    require a Microsoft Agent 365 license depending on tenant -- validated 2026-11-05 against an
    F7-licensed test tenant where CopilotPackages.Read.All alone was sufficient.
    Reads the request queue with $filter=requestStatus eq 'pending'. The List packages page says only
    a requestStatus or requestType filter returns the packages users requested, and the documented
    requestStatus values are pending, approved and rejected.
    A request filter returns only titles that contain an agent unless it also filters on
    AgentConnectors, so a second read adds that filter to see requests for tool-only MCP server packages.
    Packages are de-duplicated by id. If the second read fails and nothing was found, the check skips.
    .EXAMPLE
    Test-MPAIGOV1002
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1002',
        Title        = 'Blocked package has an open pending install or consent request',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Low',
        Permission   = 'Graph:Application:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        # Only a requestStatus or requestType filter returns the request queue; an unfiltered list is
        # the ordinary catalog. requestStatus is pending, approved or rejected, so only pending is open.
        Write-Verbose 'Reading the open package request queue (requestStatus eq pending).'
        $Packages = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'copilot/admin/catalog/packages' `
                -Filter "requestStatus eq 'pending'" -Select @('id', 'displayName', 'isBlocked', 'requestStatus', 'requestType')
        )
    } catch {
        $ErrorRecord = $_
    }
    if (-not $ErrorRecord) {
        try {
            Write-Verbose 'Reading pending requests for packages with MCP servers.'
            $McpPackages = @(
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'copilot/admin/catalog/packages' `
                    -Filter "requestStatus eq 'pending' and elementTypes/any(e:e eq 'AgentConnectors')" `
                    -Select @('id', 'displayName', 'isBlocked', 'requestStatus', 'requestType')
            )
        } catch {
            Write-Verbose "Couldn't read pending MCP server requests: $($_.Exception.Message)"
            $McpPackages = @()
            $McpUnread = $true
        }
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    $Seen = @{}
    $Packages = @(@($Packages) + @($McpPackages) | Where-Object {
        if (-not $_) { return $false }
        $Id = [string]$_.id
        if ($Id -and $Seen.ContainsKey($Id)) { return $false }
        if ($Id) { $Seen[$Id] = $true }
        return $true
    })
    $PendingBlocked = @($Packages | Where-Object { $_.isBlocked -eq $true -and [string]$_.requestStatus -eq 'pending' })
    $UnreadText = if ($McpUnread) { " Pending requests for tool-only (MCP server) packages couldn't be read and aren't reflected in this result." } else { '' }

    if ($PendingBlocked.Count -eq 0 -and $McpUnread) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: no blocked package has a pending request among what could be read.$UnreadText"
        return $null
    }

    if ($PendingBlocked.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. No blocked package has an open pending install or consent request ($($Packages.Count) pending request(s) checked)."
        )
        return $true
    }

    $Result = "Found $($PendingBlocked.Count) blocked package(s) with an open pending request.$UnreadText"
    $Result += "`n`n| Package ID | Display name | Request status | Request type |"
    $Result += "`n| --- | --- | --- | --- |"
    foreach ($Package in $PendingBlocked) {
        $DisplayName = [string]$Package.displayName
        if ([string]::IsNullOrWhiteSpace($DisplayName)) { $DisplayName = '(unnamed)' }
        $DisplayName = [System.Net.WebUtility]::HtmlEncode($DisplayName) -replace '\|', '&#124;'
        $DisplayName = $DisplayName -replace "`r?`n", ' '
        $Result += "`n| $([string]$Package.id) | $DisplayName | $([string]$Package.requestStatus) | $([string]$Package.requestType) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
