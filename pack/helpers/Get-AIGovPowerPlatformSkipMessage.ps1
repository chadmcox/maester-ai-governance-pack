function Get-AIGovPowerPlatformSkipMessage {
    <#
    .SYNOPSIS
    Returns the shared message for tests that read the Power Platform inventory and can't see it.
    .DESCRIPTION
    The Power Platform inventory API (POST /resourcequery/resources/query) supports delegated user
    sign-in only and returns 403 for service principals and managed identities, so these tests read the
    same inventory from the PowerPlatformResources table in Azure Resource Graph instead. A query that
    returns no environments at all (every tenant has at least the default environment) means the signed-in
    identity can't see the table, so the tests skip instead of passing on an empty inventory.
    .EXAMPLE
    Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (Get-AIGovPowerPlatformSkipMessage)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    "Couldn't see the Power Platform inventory. The check reads the PowerPlatformResources table in Azure " +
        'Resource Graph because the Power Platform inventory API refuses service principals. A tenant always ' +
        'has at least one environment, so zero environments means this identity cannot read the table: ' +
        'confirm Maester is connected to Azure and that the identity has Azure read access that covers it.'
}
