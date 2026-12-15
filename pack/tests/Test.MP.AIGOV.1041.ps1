function Test-MPAIGOV1041 {
    <#
    .SYNOPSIS
    Finds agent identity blueprints from other organizations whose publisher isn't verified.
    .DESCRIPTION
    Reads GET /organization for the tenant ID and GET
    /servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal with appOwnerOrganizationId and
    verifiedPublisher. A blueprint principal is foreign when appOwnerOrganizationId is set and isn't
    this tenant or a Microsoft tenant. A foreign blueprint principal fails when
    verifiedPublisher.verifiedPublisherId is empty: agents built from it act in your tenant on behalf
    of a publisher Microsoft hasn't verified. With no blueprint principal from another organization the test
    passes. When a foreign principal is returned without the verifiedPublisher property and nothing else is
    found, the test skips.

    CISA/NSA "Careful Adoption of Agentic AI Services" says to keep a trusted registry of third-party
    components and verify their origin before integrating them.

    MT.1207 checks whether foreign blueprint principals hold privileged directory roles; this test
    checks who published them.

    AIGOV.ApprovedForeignBlueprints (optional) lists the app IDs of blueprints from other organizations that you
    approved. When set, a blueprint principal from another organization (Microsoft's own excluded) that isn't
    listed fails (High), even when publisher information isn't returned. A listed blueprint still needs a verified
    publisher.
    .EXAMPLE
    Test-MPAIGOV1041
    .LINK
    https://learn.microsoft.com/entra/identity-platform/publisher-verification-overview
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1041',
        Title        = 'Agent identity blueprints from other organizations should come from a verified publisher',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'ServicePrincipal',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:SR-3',
        Permission   = ('Graph:Application:Application.Read.All', 'Graph:Application:AgentIdentityBlueprintPrincipal.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedForeignBlueprints')]
        [string[]]$ApprovedForeignBlueprints = @()
    )

    # Microsoft's first-party app-owning tenants.
    $MicrosoftTenants = @('f8cdef31-a31e-4b4a-93e4-5f571e91255a', '72f988bf-86f1-41af-91ab-2d7cd011db47')

    try {
        Write-Verbose 'Reading the tenant ID and agent identity blueprint principals.'
        $TenantId = [string](@(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'organization' -Select @('id'))[0].id)
        $Principals = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal' `
                -Select @('id', 'displayName', 'appId', 'appOwnerOrganizationId', 'verifiedPublisher')
        )
    } catch {
        $Message = "$($_.Exception.Message) $($_.ErrorDetails.Message)"
        if ($Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read blueprint principals (403). Confirm the AgentIdentityBlueprintPrincipal.Read.All permission before re-running this check."
            )
        } elseif ($Message -match '(?i)verifiedPublisher' -and $Message -match '(?i)400|badrequest|property') {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                'The agentIdentityBlueprintPrincipal API does not support selecting verifiedPublisher in this tenant. ' +
                'Publisher verification cannot be established from this response.'
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Foreign = @(
        $Principals | Where-Object {
            $Owner = [string]$_.appOwnerOrganizationId
            -not [string]::IsNullOrWhiteSpace($Owner) -and $Owner -ne $TenantId -and $Owner -notin $MicrosoftTenants
        }
    )
    $Approved = @($ApprovedForeignBlueprints | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $NotApproved = @{}
    if ($Approved.Count -gt 0) {
        $Foreign | Where-Object { -not (Test-AIGovApproved -Value ([string]$_.appId) -Approved $Approved) } |
            ForEach-Object { $NotApproved[[string]$_.appId] = $true }
    }

    # A verifiedPublisher object with no ID means unverified. A principal with no verifiedPublisher property at all
    # wasn't judged. Only principals from other organizations matter.
    $Unknown = @($Foreign | Where-Object { $null -eq $_.verifiedPublisher })

    $Findings = @(
        foreach ($Principal in $Foreign) {
            $Issues = @(
                if ($NotApproved.ContainsKey([string]$Principal.appId)) { 'not on the approved list' }
                if ($null -ne $Principal.verifiedPublisher -and [string]::IsNullOrWhiteSpace([string]$Principal.verifiedPublisher.verifiedPublisherId)) { 'no verified publisher' }
            )
            if ($Issues.Count -gt 0) {
                $Principal | Select-Object @{ n = 'Blueprint principal'; e = { [string]$_.displayName } },
                    @{ n = 'App ID'; e = { [string]$_.appId } },
                    @{ n = 'Owner tenant'; e = { [string]$_.appOwnerOrganizationId } },
                    @{ n = 'Issue'; e = { $Issues -join '; ' } }
            }
        }
    )

    $Note = if ($Unknown.Count -gt 0) {
        "Publisher information wasn't returned for $($Unknown.Count) blueprint principal(s) from other organizations."
    }

    if ($Findings.Count -eq 0 -and $Unknown.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: nothing was found in what could be read. $Note Review publisher verification manually."
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            "Well done. All $($Foreign.Count) agent identity blueprint principal(s) from other organizations pass " +
            "($($Principals.Count) blueprint principal(s) checked)."
        )
        return $true
    }

    $Result = (@(
        "Found $($Findings.Count) of $($Foreign.Count) agent identity blueprint principal(s) from other organizations that are not approved or have no verified publisher. " +
        'Confirm each vendor, then remove the ones you did not approve.'
        $Findings | ConvertTo-AIGovMarkdownTable -Property 'Blueprint principal', 'App ID', 'Owner tenant', 'Issue'
        $Note
    ) | Where-Object { $_ }) -join "`n`n"
    $Severity = if ($NotApproved.Count -gt 0) { 'High' } else { 'Medium' }
    Add-MtTestResultDetail -Result $Result -Severity $Severity
    return $false
}
