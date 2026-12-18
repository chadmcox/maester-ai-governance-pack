function Test-MPAIGOV1087 {
    <#
    .SYNOPSIS
    Finds tenant-built Copilot agent and tool packages that have no active owner.
    .DESCRIPTION
    Lists the Copilot package catalog (unfiltered, then filtered to tool element types, so packages that
    hold only MCP servers or skills are included). Keeps the tenant-built packages users can reach (any type
    other than Microsoft's or a vendor's, Test-AIGovTenantPackage): blocked packages and packages allowed
    for no one are skipped and counted.

    Reads owners from each package's detail call, GET /copilot/admin/catalog/packages/{id}. The owners
    property (packageAccessEntity: resourceId and resourceType user or group) is defined on copilotPackage,
    but Microsoft's List packages examples don't show it and the Get package details example does, so this
    check doesn't rely on the list call returning it.

    An owner is active when it is a group that still exists, or a user that exists and whose
    accountEnabled isn't false. A user or group that returns 404 counts as deleted.

    - No owner listed: a package of type custom ("Built by your organization") or shared ("Shared in your
      organization") has an empty owners collection. (Medium)
    - Every owner is disabled or deleted, for any tenant-built type. (Medium)

    Microsoft documents only microsoft, external, shared and custom as packageType values. Other tenant-built
    types, such as lob, aren't documented, and on a test tenant every lob package returned an empty owners
    list. So an empty list on those packages isn't judged: they are counted and named in the result. When no
    package can be judged at all, the check skips.

    A package whose owners couldn't all be read, and that has no active owner among those that could, is
    counted as unread. The check never passes when any package or owner couldn't be read.

    MP.AIGOV.1061 and Maester core MT.1122 check owners of Copilot Studio agents in Dataverse. This check
    reads the Copilot package catalog, which also holds agents built in Agent Builder and MCP server and
    skill packages.
    .EXAMPLE
    Test-MPAIGOV1087
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1087',
        Title        = 'Copilot agent packages should have an active owner',
        Product      = 'entra',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Permission   = ('Graph:Scope:CopilotPackages.Read.All', 'Graph:Scope:User.Read.All', 'Graph:Scope:GroupMember.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.IdentityOwnership',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading the Copilot package catalog.'
        $Packages = @(Get-AIGovCatalogPackage -Select 'id', 'displayName', 'type', 'isBlocked', 'availableTo')
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $TenantBuilt = @($Packages | Where-Object { $null -ne $_ -and $_.id -and (Test-AIGovTenantPackage -Package $_) })
    $InScope = @($TenantBuilt | Where-Object { Test-AIGovPackageUserAccessible -Package $_ })
    $Unreachable = $TenantBuilt.Count - $InScope.Count

    # One read per owner, shared across packages. Value: 'active', 'disabled', 'deleted' or 'unread'.
    $OwnerState = @{}
    $FailedReads = [System.Collections.Generic.List[string]]::new()
    # Empty owners on a type Microsoft doesn't document (lob, for example) isn't evidence of a missing owner.
    $NotJudged = [System.Collections.Generic.List[string]]::new()

    $Findings = @(
        foreach ($Package in $InScope) {
            $PackageId = [string]$Package.id
            try {
                $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "copilot/admin/catalog/packages/$PackageId"
            } catch {
                Write-Verbose "Couldn't read package $PackageId`: $($_.Exception.Message)"
                $FailedReads.Add($PackageId)
                continue
            }
            $HasOwners = if ($Detail -is [System.Collections.IDictionary]) { $Detail.Contains('owners') } else { $null -ne $Detail -and $null -ne $Detail.PSObject.Properties['owners'] }
            if (-not $HasOwners) {
                # The owners property wasn't returned at all, which isn't the same as an empty list.
                Write-Verbose "Package $PackageId detail didn't return owners."
                $FailedReads.Add($PackageId)
                continue
            }

            $Owners = @($Detail.owners | Where-Object { $null -ne $_ -and $_.resourceId })
            if ($Owners.Count -eq 0 -and [string]$Package.type -notin @('custom', 'shared')) {
                $NotJudged.Add([string]$Package.displayName)
                continue
            }
            $States = @(
                foreach ($Owner in $Owners) {
                    $Key = "$($Owner.resourceType)/$($Owner.resourceId)"
                    if (-not $OwnerState.ContainsKey($Key)) {
                        $OwnerState[$Key] = switch -Regex ([string]$Owner.resourceType) {
                            '^(?i)user$' {
                                try {
                                    $User = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "users/$($Owner.resourceId)" -Select @('id', 'accountEnabled')
                                    if ($User.accountEnabled -eq $false) { 'disabled' } else { 'active' }
                                } catch {
                                    if (Test-AIGovNotFoundError -ErrorRecord $_) { 'deleted' } else { 'unread' }
                                }
                            }
                            '^(?i)group$' {
                                try {
                                    $null = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "groups/$($Owner.resourceId)" -Select @('id')
                                    'active'
                                } catch {
                                    if (Test-AIGovNotFoundError -ErrorRecord $_) { 'deleted' } else { 'unread' }
                                }
                            }
                            default { 'unread' }
                        }
                    }
                    $OwnerState[$Key]
                }
            )

            if ($States -contains 'active') { continue }
            if ($States -contains 'unread') {
                $FailedReads.Add($PackageId)
                continue
            }

            [pscustomobject]@{
                Package      = [string]$Package.displayName
                'Package ID' = $PackageId
                Type         = [string]$Package.type
                Owners       = $Owners.Count
                Reason       = if ($Owners.Count -eq 0) { 'no owner listed' } else { 'every owner is disabled or deleted' }
            }
        }
    )

    $Notes = @()
    if ($Unreachable -gt 0) { $Notes += "$Unreachable tenant-built package(s) that are blocked or allowed for no one were skipped." }
    if ($FailedReads.Count -gt 0) { $Notes += "$($FailedReads.Count) of $($InScope.Count) package(s) or their owners couldn't be read and aren't reflected in this result." }
    if ($NotJudged.Count -gt 0) {
        $Names = @($NotJudged | Sort-Object | Select-Object -First 20 | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', '
        $More = if ($NotJudged.Count -gt 20) { ", and $($NotJudged.Count - 20) more" } else { '' }
        $Notes += "$($NotJudged.Count) package(s) of a type other than custom or shared (for example lob) list no owners and weren't judged, because Microsoft doesn't document that package type: $Names$More."
    }
    $NoteText = if ($Notes.Count -gt 0) { "`n`n" + ($Notes -join ' ') } else { '' }

    if ($InScope.Count -gt 0 -and $FailedReads.Count -eq $InScope.Count) {
        Add-MtTestResultDetail -SkippedBecause Error -Result "Couldn't read the owners of any of the $($InScope.Count) tenant-built package(s) users can reach."
        return $null
    }

    if ($Findings.Count -eq 0 -and $FailedReads.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: every package that could be read has an active owner, but $($FailedReads.Count) of $($InScope.Count) package(s) or their owners couldn't be read. Re-run the test."
        )
        return $null
    }

    $Judged = $InScope.Count - $NotJudged.Count
    if ($Findings.Count -eq 0 -and $Judged -eq 0 -and $NotJudged.Count -gt 0) {
        # Nothing was judged, so there is nothing to pass on.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "No package could be judged.$NoteText"
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $Judged tenant-built package(s) users can reach have an active owner.$NoteText"
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) tenant-built package(s) users can reach with no active owner. Add an active owner, or block the package if no one is accountable for it."
        $Findings | ConvertTo-AIGovMarkdownTable -Property 'Package', 'Package ID', 'Type', 'Owners', 'Reason'
    ) -join "`n`n"
    Add-MtTestResultDetail -Result ($Result + $NoteText) -Severity 'Medium'
    return $false
}
