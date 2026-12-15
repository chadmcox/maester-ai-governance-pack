function Test-MPAIGOV1069 {
    <#
    .SYNOPSIS
    Finds Teams apps in your organization's app catalog that request application-type resource-specific permissions.
    .DESCRIPTION
    Reads the organization catalog through Microsoft Graph (GET appCatalogs/teamsApps, distributionMethod
    organization, appDefinitions with authorization) and fails for each app whose published definition lists a
    resource-specific permission (RSC) of type application in
    authorization.requiredPermissionSet.resourceSpecificPermissions. Application-type RSC permissions let the
    app act in a team or chat without a signed-in user. No such apps is a pass. A refused call skips the test.
    .EXAMPLE
    Test-MPAIGOV1069
    .LINK
    https://learn.microsoft.com/microsoftteams/platform/graph-api/rsc/resource-specific-consent
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1069',
        Title        = 'Teams apps in the organization catalog should not request application resource-specific permissions',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-6',
        Service      = 'Graph',
        Permission   = 'Graph:Scope:AppCatalog.Read.All',
        Tag          = 'AIGOV.AccessControl',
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

    $Findings = @($Apps | Where-Object { @($_.ApplicationPermission).Count -gt 0 } | Select-Object `
            @{ n = 'App'; e = { $_.DisplayName } },
            @{ n = 'Version'; e = { $_.Version } },
            @{ n = 'Application permissions'; e = { @($_.ApplicationPermission) -join ', ' } })

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. None of the $($Apps.Count) published app(s) in the organization catalog request application resource-specific permissions. $ViewNote"
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Apps.Count) published app(s) in the organization catalog that request application resource-specific permissions."
        $Findings | Sort-Object App | ConvertTo-AIGovMarkdownTable -Property 'App', 'Version', 'Application permissions'
        $ViewNote
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
