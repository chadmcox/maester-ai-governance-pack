function Get-AIGovPackageCatalogSkipMessage {
    <#
    .SYNOPSIS
    Returns the shared dual-cause message for tests that read the Copilot package catalog.
    .DESCRIPTION
    Microsoft Learn says access to the Package Management API requires a Microsoft Agent 365 license.
    A live run on 2026-11-05 reached GET /copilot/admin/catalog/packages on an F7-licensed test tenant
    with CopilotPackages.Read.All consented. A 403 does not, by itself, prove a license gap: it is
    equally consistent with the permission never having been consented. Every MP.AIGOV test that reads
    this endpoint shares this wording instead of each guessing at a single cause.
    .EXAMPLE
    Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    "Couldn't read the Copilot package catalog (403). Microsoft says this API requires a Microsoft " +
        'Agent 365 license, and it needs the CopilotPackages.Read.All permission -- confirm both ' +
        'before re-running this check.'
}
