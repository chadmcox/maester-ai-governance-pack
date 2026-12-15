function Get-AIGovTeamsOrgApp {
    <#
    .SYNOPSIS
    Returns one row per published definition of each Teams app in your organization's app catalog.
    .DESCRIPTION
    GET appCatalogs/teamsApps filtered to distributionMethod eq 'organization', with appDefinitions expanded
    (bot and authorization). Maester's Invoke-MtGraphRequest follows @odata.nextLink. Microsoft's reference says
    the API is supported in user context and lists AppCatalog.Read.All as the application permission; service
    principal behavior hasn't been tested here. Only published definitions are returned, because those are what
    users can install. Apps with no published definition are left out.
    .EXAMPLE
    Get-AIGovTeamsOrgApp
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param()

    # Pass these as -QueryParameters. Maester 3.0.0 splits a query string in -RelativeUri on every '=', which cuts
    # the nested $expand off and makes Graph return 400 BadRequest.
    $Query = @{
        '$filter' = "distributionMethod eq 'organization'"
        '$expand' = 'appDefinitions($expand=bot;$select=id,teamsAppId,version,publishingState,lastModifiedDateTime,createdBy,authorization,bot)'
    }
    foreach ($App in @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'appCatalogs/teamsApps' -QueryParameters $Query)) {
        foreach ($Definition in @($App.appDefinitions | Where-Object { $_.publishingState -eq 'published' })) {
            $Rsc = @($Definition.authorization.requiredPermissionSet.resourceSpecificPermissions | Where-Object { $null -ne $_ })
            [pscustomobject]@{
                AppId                 = [string]$App.id
                DisplayName           = [string]$App.displayName
                Version               = [string]$Definition.version
                HasBot                = [bool]$Definition.bot
                BotId                 = [string]$Definition.bot.id
                CreatedBy             = [string]$Definition.createdBy.user.id
                LastModified          = [string]$Definition.lastModifiedDateTime
                ApplicationPermission = @($Rsc | Where-Object { $_.permissionType -eq 'application' } | ForEach-Object { [string]$_.permissionValue })
            }
        }
    }
}
