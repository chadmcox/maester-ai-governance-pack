<#
.SYNOPSIS
Reports usage for each tenant-built agent, with a tenant-level note on spending policies.
.DESCRIPTION
Information only: nothing passes or fails. Read-only (GET only).

One object per tenant-built agent package with the usage the package detail returns for the last 30 days
(activeUsers, totalSessions, totalRunTimeInHours, exceptionRate) and lastUsedDateTime. A value the API doesn't return
stays empty; empty is not zero. Packages with tools but no agent aren't listed: they return no usage.

The enabled spending policies are counted and written to the host. They apply to users and groups, not to agents, so
they don't show that any one agent has a cap. Resource-based (per-agent) policies in the Microsoft 365 admin center
and per-agent limits in the Power Platform admin center are not checked.

Needs: Microsoft.Graph.Authentication. Delegated permissions: CopilotPackages.Read.All, and
CopilotCostManagement-Policy.Read.All (beta API) for the policy count. The Package Management API needs a Microsoft
Agent 365 license and is in the global cloud only.
.EXAMPLE
./Get-AgentUsageReport.ps1 | Export-Csv -NoTypeInformation agent-usage.csv
.LINK
https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagedetail
.LINK
https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy
#>
[CmdletBinding()]
param()

function Get-GraphPage([string]$Uri) {
    do {
        $Page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject
        $Page.value
        $Uri = $Page.'@odata.nextLink'
    } while ($Uri)
}

$RequiredScopes = @('CopilotPackages.Read.All', 'CopilotCostManagement-Policy.Read.All')
$GrantedScopes = (Get-MgContext).Scopes
if (@($RequiredScopes | Where-Object { $_ -notin $GrantedScopes }).Count -gt 0) {
    Connect-MgGraph -Scopes $RequiredScopes -NoWelcome
}

try {
    $Enabled = @(Get-GraphPage 'https://graph.microsoft.com/beta/copilot/costManagement/spendingPolicies' | Where-Object status -EQ 'enabled')
    $AllUsers = @($Enabled | Where-Object '@odata.type' -Match 'allUsersSpendingPolicy$').Count
    $Groups = @($Enabled | Where-Object '@odata.type' -Match 'selectedGroupsSpendingPolicy$').Count
    Write-Host "Enabled spending policies: $AllUsers for all users, $Groups for selected groups. They don't cap individual agents."
} catch {
    Write-Warning "Couldn't read spending policies: $($_.Exception.Message)"
}
Write-Host 'Not checked: per-agent caps (resource-based policies and Power Platform agent limits).'

$Base = 'https://graph.microsoft.com/v1.0/copilot/admin/catalog/packages'
Get-GraphPage $Base |
    Where-Object { $_.type -notin 'firstParty', 'microsoft', 'thirdParty', 'external' } |
    ForEach-Object {
        $Package = $_
        $Detail = try { Invoke-MgGraphRequest -Method GET -Uri "$Base/$($Package.id)" -OutputType PSObject } catch { Write-Verbose "Couldn't read $($Package.id): $($_.Exception.Message)" }
        $Package | Select-Object @{ n = 'PackageId'; e = { $_.id } },
            @{ n = 'DisplayName'; e = { $_.displayName } },
            @{ n = 'Type'; e = { $_.type } },
            @{ n = 'Blocked'; e = { $_.isBlocked } },
            @{ n = 'ActiveUsers30Days'; e = { $Detail.activeUsers } },
            @{ n = 'LastUsed'; e = { $Detail.lastUsedDateTime } },
            @{ n = 'Sessions30Days'; e = { $Detail.totalSessions } },
            @{ n = 'RunTimeHours30Days'; e = { $Detail.totalRunTimeInHours } },
            @{ n = 'ExceptionRate'; e = { $Detail.exceptionRate } },
            @{ n = 'DetailRead'; e = { $null -ne $Detail } }
    }
