<#
.SYNOPSIS
Answers two open questions about the Copilot package catalog: which tool packages the unfiltered list misses,
and whether package owners are filled in.
.DESCRIPTION
Dev tool, not part of the installable pack. Read-only (GET only).

1. Lists the catalog without a filter and again filtered to tool element types (AgentConnectors, AgentSkills),
   then returns the packages that only the filtered call found.
2. Reads the detail of a few tenant-built packages (lob, shared or custom) from either list and returns their
   owners. A live tenant on 2026-12-04 returned 'lob' for packages published to the organization.

Returns one object per row: Question, DisplayName, Type, Detail. Counts are written to the host.

Needs: Microsoft.Graph.Authentication. Delegated permission: CopilotPackages.Read.All. The Package
Management API needs a Microsoft Agent 365 license and is in the global cloud only.
.PARAMETER ApiVersion
Graph version to call: v1.0 (default) or beta. If owners come back empty on v1.0, run again with beta.
.PARAMETER OwnerSample
How many tenant-built packages to read for owners. Default: 10.
.EXAMPLE
./Get-PackageOpenQuestion.ps1 | Format-Table -AutoSize
.EXAMPLE
./Get-PackageOpenQuestion.ps1 -ApiVersion beta | Export-Csv -NoTypeInformation package-questions.csv
.LINK
https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list
#>
[CmdletBinding()]
param(
    [ValidateSet('v1.0', 'beta')]
    [string]$ApiVersion = 'v1.0',
    [ValidateRange(1, 200)]
    [int]$OwnerSample = 10
)

function Get-Package([string]$Uri) {
    do {
        $Page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject
        $Page.value
        $Uri = $Page.'@odata.nextLink'
    } while ($Uri)
}

# Reuse an existing sign-in that already has the permission.
if ((Get-MgContext).Scopes -notcontains 'CopilotPackages.Read.All') {
    Connect-MgGraph -Scopes 'CopilotPackages.Read.All' -NoWelcome
}

$Base = "https://graph.microsoft.com/$ApiVersion/copilot/admin/catalog/packages"
$Agents = @(Get-Package $Base)
$Tools = @(Get-Package "${Base}?`$filter=elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')")
$Missed = @($Tools | Where-Object id -NotIn $Agents.id)
Write-Host "Unfiltered: $($Agents.Count). Tool filter: $($Tools.Count). Missed by the unfiltered list: $($Missed.Count)."

$Missed | Select-Object @{ n = 'Question'; e = { 'Missed by unfiltered list' } },
    @{ n = 'DisplayName'; e = { $_.displayName } },
    @{ n = 'Type'; e = { $_.type } },
    @{ n = 'Detail'; e = { $_.elementTypes -join ';' } }

@($Agents) + @($Missed) | Where-Object type -In 'lob', 'shared', 'custom' | Select-Object -First $OwnerSample |
    ForEach-Object { Invoke-MgGraphRequest -Method GET -Uri "$Base/$($_.id)" -OutputType PSObject } |
    Select-Object @{ n = 'Question'; e = { 'Owners' } },
        @{ n = 'DisplayName'; e = { $_.displayName } },
        @{ n = 'Type'; e = { $_.type } },
        @{ n = 'Detail'; e = {
                $Owners = $_.owners | Where-Object { $_ } | ForEach-Object { "$($_.resourceType):$($_.resourceId)" }
                if ($Owners) { $Owners -join '; ' } else { '(none returned)' }
            } }
