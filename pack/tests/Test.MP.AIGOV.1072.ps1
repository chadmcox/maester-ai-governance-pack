function Test-MPAIGOV1072 {
    <#
    .SYNOPSIS
    Finds admin consent requests that have waited longer than the allowed number of days.
    .DESCRIPTION
    Reads Microsoft Entra admin consent requests that have at least one user request still InProgress,
    and dates each one from the oldest InProgress user request (createdDateTime). A request older than
    AIGOV.MaxPendingRequestDays (default 14) fails the check.

    This covers consent requests for every app, not only agents. Requests exist only when the admin
    consent workflow is on, and they expire after the workflow's requestDurationInDays. When nothing
    is overdue but the workflow is off with no pending requests, or requests expire at or before the
    limit, the check is skipped, not passed, because it couldn't have found anything. Agent package
    requests in the Microsoft 365 admin center aren't dated by this check.
    .EXAMPLE
    Test-MPAIGOV1072
    .LINK
    https://learn.microsoft.com/graph/api/appconsentapprovalroute-list-appconsentrequests?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/api/appconsentrequest-list-userconsentrequests?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1072',
        Title        = 'Admin consent requests should be decided within the review limit',
        Product      = 'entra',
        Feature      = 'access-control',
        Area         = 'ai',
        ResourceType = 'Application',
        Severity     = 'Low',
        Permission   = ('Graph:Scope:ConsentRequest.Read.All', 'Graph:Scope:Policy.Read.All'),
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.MaxPendingRequestDays')]
        [ValidateRange(1, 365)]
        [int]$MaxPendingRequestDays = 14
    )

    try {
        $Requests = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'identityGovernance/appConsent/appConsentRequests' `
                -Filter "userConsentRequests/any (u:u/status eq 'InProgress')" | Where-Object { $_ -and $_.id })
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                'Couldn''t read admin consent requests. This needs ConsentRequest.Read.All and, for a signed-in user, ' +
                'a role such as Global Reader, Cloud Application Administrator or Application Administrator.'
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $Policy = $null
    try {
        $Policy = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'policies/adminConsentRequestPolicy'
    } catch {
        Write-Verbose "Couldn't read the admin consent request policy: $($_.Exception.Message)"
    }

    $Now = [datetime]::UtcNow
    $Unread = [System.Collections.Generic.List[string]]::new()
    $Findings = @(
        foreach ($Request in $Requests) {
            $Name = if ([string]::IsNullOrWhiteSpace([string]$Request.appDisplayName)) { [string]$Request.appId } else { [string]$Request.appDisplayName }
            try {
                $Waiting = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "identityGovernance/appConsent/appConsentRequests/$($Request.id)/userConsentRequests" `
                        -Filter "status eq 'InProgress'" | Where-Object { $_ })
            } catch {
                Write-Verbose "Couldn't read user requests for $($Request.id): $($_.Exception.Message)"
                $Unread.Add("user requests for $Name")
                continue
            }
            if ($Waiting.Count -eq 0) { continue }

            $Created = @($Waiting | ForEach-Object { ConvertTo-AIGovUtcDate -Value $_.createdDateTime } | Where-Object { $_ } | Sort-Object)
            if ($Created.Count -lt $Waiting.Count) { $Unread.Add("a request date for $Name") }
            if ($Created.Count -eq 0) { continue }

            $Age = [int][math]::Floor(($Now - $Created[0]).TotalDays)
            if ($Age -le $MaxPendingRequestDays) { continue }

            [pscustomobject]@{
                App                     = $Name
                'App ID'                = [string]$Request.appId
                'Waiting since (UTC)'   = $Created[0].ToString('yyyy-MM-dd')
                Days                    = $Age
                'Users waiting'         = $Waiting.Count
                'Permissions asked for' = @($Request.pendingScopes | ForEach-Object { $_.displayName } | Where-Object { $_ }) -join ', '
            }
        }
    )

    $Scope = 'This covers consent requests for every app, not only agents.'

    if ($Findings.Count -gt 0) {
        $Result = @(
            "Found $($Findings.Count) admin consent request(s) waiting more than $MaxPendingRequestDays days. Approve, deny or block each one. $Scope"
            $Findings | Sort-Object -Property @{ Expression = 'Days'; Descending = $true }, App |
                ConvertTo-AIGovMarkdownTable -Property 'App', 'App ID', 'Waiting since (UTC)', 'Days', 'Users waiting', 'Permissions asked for'
        ) -join "`n`n"
        if ($Unread.Count -gt 0) {
            $Result += "`n`nCouldn't read: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). These aren't reflected in this result."
        }
        Add-MtTestResultDetail -Result $Result -Severity 'Low'
        return $false
    }

    if (-not $Policy) { $Unread.Add('the admin consent request policy') }
    if ($Unread.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: nothing that could be read is overdue, but these couldn't be read: $($Unread -join '; ')."
        )
        return $null
    }

    if ($Requests.Count -eq 0 -and [string]$Policy.isEnabled -eq 'false') {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'The admin consent workflow is off and no request is pending, so there is nothing to age.'
        )
        return $null
    }

    $Expiry = [int]$Policy.requestDurationInDays
    if ($Expiry -gt 0 -and $Expiry -le $MaxPendingRequestDays) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Requests expire after $Expiry day(s), which isn't longer than the $MaxPendingRequestDays-day limit, so none can be reported as overdue. Set AIGOV.MaxPendingRequestDays below $Expiry."
        )
        return $null
    }

    Add-MtTestResultDetail -Result "Well done. No admin consent request has waited more than $MaxPendingRequestDays days ($($Requests.Count) pending). $Scope"
    return $true
}
