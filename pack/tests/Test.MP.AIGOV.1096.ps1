function Test-MPAIGOV1096 {
    <#
    .SYNOPSIS
    Finds enabled agent identities backed by a Client ID Metadata Document (CIMD) whose URL isn't on your approved list.
    .DESCRIPTION
    Reads GET /beta/servicePrincipals/microsoft.graph.agentIdentity?$filter=hasClientIdMetadataDocument eq true&$count=true
    with the header ConsistencyLevel: eventual, which Microsoft requires for this filter, and follows @odata.nextLink.
    It selects id, displayName, accountEnabled, clientIdMetadataDocumentUrl and createdDateTime.

    A CIMD client identifies itself by the HTTPS URL of its metadata document. Under the default consent policy,
    any user can sign in to a CIMD client and so create an agent identity in the tenant. Microsoft warns that
    anyone can publish a CIMD document and that controlling a URL doesn't make a client trustworthy. Entra has no
    tenant-managed allowlist or blocklist for CIMD URLs, so this test compares each URL with AIGOV.ApprovedCimdClientUrls.

    An enabled CIMD-backed agent identity (accountEnabled isn't false) fails when its clientIdMetadataDocumentUrl
    isn't on the list. Entries are exact canonical URLs, with no wildcards. The comparison ignores case, leading
    and trailing spaces, and a trailing slash. Disabled CIMD-backed identities are listed for information only.

    With no approved list, the test skips and lists the enabled CIMD-backed identities, because it can't judge
    them. It skips as not authorized on a 403, and with an error when Graph rejects the query (for example a 400
    because the filter isn't available in the tenant or cloud). CIMD support is in preview and the properties
    are Microsoft Graph beta only.
    .EXAMPLE
    Test-MPAIGOV1096
    .LINK
    https://learn.microsoft.com/entra/agent-id/manage-client-id-metadata-document-clients
    .LINK
    https://learn.microsoft.com/entra/agent-id/client-id-metadata-documents
    .LINK
    https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta
    .LINK
    https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-beta
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1096',
        Title        = 'Enabled CIMD-backed agent identities should be on your approved client list',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Permission   = ('Graph:Scope:Application.Read.All', 'Graph:Scope:AgentIdentity.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedCimdClientUrls')]
        [string[]]$ApprovedClientUrls = @()
    )

    $MaxPages = 500
    $Truncated = $false
    try {
        Write-Verbose 'Reading agent identities backed by a Client ID Metadata Document.'
        # Invoke-MgGraphRequest, not Invoke-MtGraphRequest: the filter needs the ConsistencyLevel header.
        $Uri = '/beta/servicePrincipals/microsoft.graph.agentIdentity?$filter=hasClientIdMetadataDocument eq true&$count=true' +
            '&$select=id,displayName,accountEnabled,clientIdMetadataDocumentUrl,createdDateTime'
        $Pages = 0
        $Identities = @(
            do {
                $Response = Invoke-MgGraphRequest -Method GET -Uri $Uri -Headers @{ ConsistencyLevel = 'eventual' } -ErrorAction Stop
                $Response.value | Where-Object { $null -ne $_ }
                $Uri = [string]$Response.'@odata.nextLink'
                $Pages++
            } while ($Uri -and $Pages -lt $MaxPages)
        )
        $Truncated = [bool]$Uri
    } catch {
        $Message = "$($_.Exception.Message) $($_.ErrorDetails.Message)"
        if ($Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read agent identities (403). Confirm the AgentIdentity.Read.All permission before re-running this check. A signed-in user who doesn't own the agents also needs a role such as Agent ID Administrator."
            )
        } elseif ($Message -match '(?i)\b400\b|badrequest|bad request|unsupported|not supported') {
            Add-MtTestResultDetail -SkippedBecause Error -Result (
                "Microsoft Graph rejected the query for CIMD-backed agent identities (filter on hasClientIdMetadataDocument with `$count=true). " +
                'CIMD support is in preview and the property is Microsoft Graph beta only, so it may not be available in this tenant or cloud yet. ' +
                "Graph said: $(ConvertTo-AIGovMarkdownCell -Text $_.Exception.Message)"
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Approved = @($ApprovedClientUrls | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim().TrimEnd('/') })
    $Rows = @($Identities | ForEach-Object {
            $Created = ConvertTo-AIGovUtcDate -Value $_.createdDateTime
            [pscustomobject]@{
                'Agent identity' = [string]$_.displayName
                'Object ID'      = [string]$_.id
                'CIMD URL'       = [string]$_.clientIdMetadataDocumentUrl
                'Created'        = if ($Created) { $Created.ToString('yyyy-MM-dd') } else { '' }
                Enabled          = $_.accountEnabled -ne $false
                Key              = ([string]$_.clientIdMetadataDocumentUrl).Trim().TrimEnd('/')
            }
        } | Sort-Object 'Agent identity', 'CIMD URL')
    $Enabled = @($Rows | Where-Object Enabled)
    $Disabled = @($Rows | Where-Object { -not $_.Enabled })
    $Columns = @('Agent identity', 'CIMD URL', 'Created', 'Object ID')

    $Notes = @(
        if ($Disabled.Count -gt 0) {
            "For information: $($Disabled.Count) disabled CIMD-backed agent identit(ies). They can't sign in and aren't judged. Delete the ones you no longer need."
            $Disabled | ConvertTo-AIGovMarkdownTable -Property $Columns
        }
        if ($Truncated) { "Stopped after $MaxPages pages of agent identities; the rest weren't read and aren't reflected in this result." }
    )

    if ($Enabled.Count -eq 0) {
        if ($Truncated) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "Partial check: no enabled CIMD-backed agent identity was found in the first $MaxPages pages, but the rest weren't read."
            )
            return $null
        }
        Add-MtTestResultDetail -Result (@('Well done. No enabled agent identity is backed by a Client ID Metadata Document (CIMD).') + $Notes -join "`n`n")
        return $true
    }

    if ($Approved.Count -eq 0) {
        $List = ($Enabled | ForEach-Object { "$(ConvertTo-AIGovMarkdownCell -Text $_.'Agent identity') ($(ConvertTo-AIGovMarkdownCell -Text $_.'CIMD URL'))" }) -join '; '
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "No approved list is set, so $($Enabled.Count) enabled CIMD-backed agent identit(ies) can't be judged: $List. " +
            'Review each client, then add the URLs you trust to AIGOV.ApprovedCimdClientUrls.'
        ) -Result (@(
                "$($Enabled.Count) enabled CIMD-backed agent identit(ies):"
                $Enabled | ConvertTo-AIGovMarkdownTable -Property $Columns
            ) + $Notes -join "`n`n")
        return $null
    }

    $Findings = @($Enabled | Where-Object { -not $_.Key -or $_.Key -notin $Approved })
    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) enabled CIMD-backed agent identit(ies) whose URL isn't in AIGOV.ApprovedCimdClientUrls. Anyone can publish a CIMD document, so review each client, then approve its URL or disable or delete the agent identity."
            $Findings | ConvertTo-AIGovMarkdownTable -Property $Columns
            "$($Enabled.Count - $Findings.Count) of $($Enabled.Count) enabled CIMD-backed agent identit(ies) are on the approved list."
        ) + $Notes -join "`n`n"
        Add-MtTestResultDetail -Result $Result -Severity 'Medium'
        return $false
    }

    if ($Truncated) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: all $($Enabled.Count) enabled CIMD-backed agent identit(ies) read are approved, but only the first $MaxPages pages were read."
        )
        return $null
    }

    Add-MtTestResultDetail -Result (@("Well done. All $($Enabled.Count) enabled CIMD-backed agent identit(ies) are on the approved list.") + $Notes -join "`n`n")
    return $true
}
