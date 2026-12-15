function Test-MPAIGOV1068 {
    <#
    .SYNOPSIS
    Lists Teams apps in your organization's app catalog that contain a bot, for review.
    .DESCRIPTION
    Reads the organization catalog through Microsoft Graph (GET appCatalogs/teamsApps, distributionMethod
    organization, appDefinitions with bot expanded) and lists every app whose published definition contains a
    bot. A bot in a custom app can answer users and call services on their behalf, so each should have a known
    owner and purpose. This is a review list, not proof of a misconfiguration. No bot apps is a pass. Microsoft
    documents the API for user sign-in and lists AppCatalog.Read.All as the application permission; service
    principal use hasn't been tested, so a refused call skips the test.
    .EXAMPLE
    Test-MPAIGOV1068
    .LINK
    https://learn.microsoft.com/graph/api/appcatalogs-list-teamsapps
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1068',
        Title        = 'Teams apps with a bot in the organization catalog should be reviewed',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:CM-8',
        Service      = 'Graph',
        Permission   = 'Graph:Scope:AppCatalog.Read.All',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Learn: the API works in user context, not the admin view, and follows app permission policies.
    $ViewNote = "This covers the apps the signed-in identity can see; app permission policies can hide apps from it."

    try {
        $Apps = @(Get-AIGovTeamsOrgApp)
    } catch {
        $Reason = if ("$($_.ErrorDetails.Message) $($_.Exception.Message)" -match '"message":"([^"]+)"') { $Matches[1] } else { $_.Exception.Message }
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't read the Teams app catalog, which needs AppCatalog.Read.All. Error: $Reason" -SkippedError $_
        return $null
    }

    $Bots = @($Apps | Where-Object { $_.HasBot })
    if ($Bots.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. None of the $($Apps.Count) published app(s) in the organization catalog contain a bot. $ViewNote"
        return $true
    }

    $Result = @(
        "Found $($Bots.Count) of $($Apps.Count) published app(s) in the organization catalog that contain a bot."
        $Bots | Sort-Object DisplayName | ConvertTo-AIGovMarkdownTable -Property 'DisplayName', 'Version', 'BotId', 'CreatedBy', 'LastModified'
        "This is a review list: confirm each bot has a known owner and purpose. $ViewNote"
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
