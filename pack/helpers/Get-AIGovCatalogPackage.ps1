function Get-AIGovCatalogPackage {
    <#
    .SYNOPSIS
    Lists Copilot catalog packages, including packages that contain only tools.
    .DESCRIPTION
    An unfiltered list returns only titles that contain an agent. This makes that call and a second one
    filtered to tool element types (MCP servers and skills), and returns each package once. Confirmed on a
    test tenant on 2026-12-04: 481 packages came back only from the filtered call. Either call failing
    throws, so a check never passes on half a catalog.
    .PARAMETER Select
    Package properties to request.
    .EXAMPLE
    Get-AIGovCatalogPackage -Select 'id', 'displayName', 'elementTypes'
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Select
    )

    $Packages = @(
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'copilot/admin/catalog/packages' -Select $Select
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'copilot/admin/catalog/packages' -Select $Select `
            -Filter "elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')"
    )

    $Seen = @{}
    foreach ($Package in $Packages) {
        if (-not $Package) { continue }
        $Id = [string]$Package.id
        if ($Id) {
            if ($Seen.ContainsKey($Id)) { continue }
            $Seen[$Id] = $true
        }
        $Package
    }
}
