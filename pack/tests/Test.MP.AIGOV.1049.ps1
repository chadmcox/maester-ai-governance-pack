function Test-MPAIGOV1049 {
    <#
    .SYNOPSIS
    Checks that agents can't share SharePoint and OneDrive content with people outside the organization.
    .DESCRIPTION
    Reads the SharePoint tenant settings (Get-MtSpo, which uses Get-PnPTenant) and checks
    RestrictExternalSharingForAgents. When it's True, agentic users (agents with their own user identity)
    can't share content with external users. It doesn't cover sharing that an agent does as a signed-in
    person. RestrictExternalSharing, the list of blueprint IDs that are blocked individually, is reported
    when SharePoint returns it; it doesn't change the result, because other blueprints stay unrestricted.
    Microsoft lists a Microsoft Agent 365 or Microsoft 365 E7 license as a prerequisite.

    Passes when RestrictExternalSharingForAgents is True, or when external sharing is off for the whole
    tenant (SharingCapability is Disabled), because then nothing can be shared outside. Fails (Medium)
    otherwise. Skips when the setting isn't returned: the setting is in preview, and older PnP.PowerShell
    versions don't read it.
    .EXAMPLE
    Test-MPAIGOV1049
    .LINK
    https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant?view=sharepoint-ps
    .LINK
    https://learn.microsoft.com/sharepoint/agentic-users-governance-restrict-share-external-agentic-users
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1049',
        Title        = 'Agentic users should not be able to share SharePoint content with external users',
        Product      = 'sharepoint',
        Feature      = 'external-sharing',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-21',
        Permission   = 'SharePointOnline:Role:SharePoint Administrator',
        Service      = 'SharePointOnline',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $Tenant = Get-MtSpo
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't read the SharePoint tenant settings." -SkippedError $_
        return $null
    }

    $Sharing = [string]$Tenant.SharingCapability
    $Property = $Tenant.PSObject.Properties['RestrictExternalSharingForAgents']
    $Restricted = $Property -and $Property.Value -eq $true

    $Blueprints = @($Tenant.RestrictExternalSharing | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ })
    $Table = @(
        '| Setting | Value |'
        '| --- | --- |'
        "| RestrictExternalSharingForAgents | $(if ($Property) { $Property.Value } else { 'Not returned' }) |"
        "| SharingCapability | $(if ($Sharing) { $Sharing } else { 'Not returned' }) |"
        "| Blueprints blocked individually (RestrictExternalSharing) | $(if ($Blueprints.Count) { $Blueprints -join ', ' } else { 'None returned' }) |"
    ) -join "`n"

    if ($Restricted) {
        Add-MtTestResultDetail -Result "Well done. Agentic users can't share SharePoint or OneDrive content with external users.`n`n$Table"
        return $true
    }
    if ($Sharing -eq 'Disabled') {
        Add-MtTestResultDetail -Result "Well done. External sharing is off for the whole tenant, so agentic users can't share content outside.`n`n$Table"
        return $true
    }
    if (-not $Property) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "SharePoint didn't return RestrictExternalSharingForAgents. The setting is in preview and may not be in your tenant yet, or your PnP.PowerShell version doesn't read it. External sharing is $Sharing."
        )
        return $null
    }

    Add-MtTestResultDetail -Severity 'Medium' -Result (
        "Agentic users can share SharePoint and OneDrive content with external users, except those of any blueprint listed as blocked. External sharing is $Sharing for the tenant. Microsoft lists a Microsoft Agent 365 or Microsoft 365 E7 license for this setting.`n`n$Table"
    )
    return $false
}
