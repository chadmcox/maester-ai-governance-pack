function Test-MPAIGOV1036 {
    <#
    .SYNOPSIS
    Finds enabled agent identities whose sponsors are all disabled or gone.
    .DESCRIPTION
    Reads GET /servicePrincipals/microsoft.graph.agentIdentity, then each enabled agent identity's
    sponsors (GET /servicePrincipals/{id}/microsoft.graph.agentIdentity/sponsors). A sponsor counts
    as active when it is a group, or has accountEnabled true. A sponsor returned without accountEnabled
    (Graph returns limited properties for objects the app can't read) is unknown, not active. An enabled agent
    identity fails when it has no active sponsor: no sponsors left, or every sponsor's account is
    disabled.

    Microsoft Entra requires a sponsor when an agent identity is created, so this state usually
    follows a sponsor leaving without a Lifecycle Workflows sponsor transfer. CISA's draft SCuBA agent
    baseline (MS.SI.3.1) says every agent SHALL have a sponsor and an owner.

    Reading agent identity sponsors needs AgentIdentity.ReadWrite.All (a write permission the pack doesn't
    request). Reading whether a sponsor's account is enabled needs User.Read.All.

    MT.1205 checks sponsors on blueprints and blueprint principals only; MP.AIGOV.1004 flags exactly
    one sponsor with zero owners. This test covers agent identities whose sponsor accountability
    has already lapsed.
    .EXAMPLE
    Test-MPAIGOV1036
    .LINK
    https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers
    .LINK
    https://learn.microsoft.com/entra/id-governance/agent-sponsor-tasks
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1036',
        Title        = 'Enabled agent identities should have at least one active sponsor',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:AgentIdentity.Read.All', 'Graph:Application:User.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.IdentityOwnership',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading agent identities.'
        $Identities = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' `
                -Select @('id', 'displayName', 'appId', 'accountEnabled')
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read agent identities (403). Confirm the AgentIdentity.Read.All permission before re-running this check."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Enabled = @($Identities | Where-Object { $null -ne $_ -and $_.accountEnabled -ne $false })
    $FailedReads = [System.Collections.Generic.List[string]]::new()
    $SponsorsDenied = $false
    $UnknownState = [System.Collections.Generic.List[string]]::new()

    $Findings = @(
        foreach ($Identity in $Enabled) {
            try {
                $Sponsors = @(
                    Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Identity.id)/microsoft.graph.agentIdentity/sponsors" `
                        -Select @('id', 'displayName', 'accountEnabled') | Where-Object { $null -ne $_ }
                )
            } catch {
                Write-Verbose "Couldn't read sponsors for $($Identity.id): $($_.Exception.Message)"
                $FailedReads.Add([string]$Identity.id)
                if ($_.Exception.Message -match '(?i)403|forbidden|authorization') { $SponsorsDenied = $true }
                continue
            }

            $Active = @($Sponsors | Where-Object {
                    [string]$_.'@odata.type' -match 'group' -or $_.accountEnabled -eq $true
                })
            if ($Active.Count -eq 0 -and @($Sponsors | Where-Object { $null -eq $_.accountEnabled -and [string]$_.'@odata.type' -notmatch 'group' }).Count -gt 0) {
                $UnknownState.Add([string]$Identity.id)
            } elseif ($Active.Count -eq 0) {
                $Identity | Select-Object @{ n = 'Agent identity'; e = { [string]$_.displayName } },
                    @{ n = 'Object ID'; e = { [string]$_.id } },
                    @{ n = 'Sponsors'; e = { $Sponsors.Count } },
                    @{ n = 'Reason'; e = { if ($Sponsors.Count -eq 0) { 'no sponsor' } else { 'every sponsor is disabled' } } }
            }
        }
    )

    $PermissionNote = if ($SponsorsDenied) {
        ' Reading agent identity sponsors needs AgentIdentity.ReadWrite.All, and Microsoft Learn lists delegated access as not supported.'
    } else { '' }

    $UnknownText = "$($UnknownState.Count) agent identit(ies) have no sponsor known to be active and at least one whose accountEnabled wasn't returned (needs User.Read.All)."

    $ReadNote = if ($FailedReads.Count -gt 0) {
        "`n`n$($FailedReads.Count) agent identit(ies) couldn't be read and aren't reflected in this result.$PermissionNote"
    } else { '' }
    if ($UnknownState.Count -gt 0) { $ReadNote += "`n`n$UnknownText" }

    if ($Enabled.Count -gt 0 -and $FailedReads.Count -eq $Enabled.Count) {
        $Because = if ($SponsorsDenied) { 'NotAuthorized' } else { 'Error' }
        Add-MtTestResultDetail -SkippedBecause $Because -Result "Couldn't read sponsors for any of the $($Enabled.Count) enabled agent identities.$PermissionNote"
        return $null
    }

    if ($Findings.Count -eq 0 -and $FailedReads.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: nothing was found in what could be read, but sponsors couldn't be read for $($FailedReads.Count) of $($Enabled.Count) enabled agent identities.$PermissionNote"
        return $null
    }

    if ($Findings.Count -eq 0 -and $UnknownState.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: nothing was found in what could be read. $UnknownText"
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Enabled.Count) enabled agent identit(ies) have an active sponsor."
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) enabled agent identit(ies) with no active sponsor. Assign a sponsor, or disable the agent identity if no one owns its purpose."
        $Findings | ConvertTo-AIGovMarkdownTable -Property 'Agent identity', 'Object ID', 'Sponsors', 'Reason'
    ) -join "`n`n"
    Add-MtTestResultDetail -Result ($Result + $ReadNote) -Severity 'Medium'
    return $false
}
