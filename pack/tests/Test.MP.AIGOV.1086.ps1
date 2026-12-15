function Test-MPAIGOV1086 {
    <#
    .SYNOPSIS
    Finds active Microsoft Entra health alerts for large increases in Agent ID sign-in failures.
    .DESCRIPTION
    Reads GET /beta/reports/healthMonitoring/alerts (alerts from the past 30 days) with the header
    Prefer: include-unknown-enum-members, and follows @odata.nextLink. Without that header Graph returns
    the Agent ID alert types as unknownFutureValue. An alert fails when:

    - alertType is agentIdAutonomousSignInFailure or agentIdInteractiveSignInFailure, and
    - state is active.

    Microsoft Entra Health monitoring raises these when Agent ID sign-in failures rise sharply, which
    can mean an expired or removed agent credential, a broken federated trust, a Conditional Access
    change, or someone guessing. Resolved alerts are counted for information. An alert says that
    failures rose. It doesn't say why.

    Microsoft Entra health monitoring alerts are in preview. Microsoft requires a non-trial Microsoft Entra ID
    P1 or P2 license and at least 100 monthly active users to view alerts and get notifications. This test
    can't read either, so it takes any returned alert (of any type) as proof that the tenant gets alerts.
    When none is returned, it skips: an empty list isn't evidence that agent sign-ins are healthy. It also
    skips when the alerts can't be read.
    .EXAMPLE
    Test-MPAIGOV1086
    .LINK
    https://learn.microsoft.com/graph/api/healthmonitoring-healthmonitoringroot-list-alerts?view=graph-rest-beta
    .LINK
    https://learn.microsoft.com/entra/identity/monitoring-health/scenario-health-agent-id-autonomous-sign-ins
    .LINK
    https://learn.microsoft.com/entra/identity/monitoring-health/scenario-health-agent-id-interactive-sign-ins
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1086',
        Title        = 'There should be no active Microsoft Entra health alerts for Agent ID sign-in failures',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:SI-4',
        Permission   = 'Graph:Application:HealthMonitoringAlert.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Monitoring',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $AgentAlertTypes = @('agentIdAutonomousSignInFailure', 'agentIdInteractiveSignInFailure')

    try {
        Write-Verbose 'Reading Microsoft Entra health monitoring alerts.'
        # Invoke-MgGraphRequest, not Invoke-MtGraphRequest: the Prefer header is needed to see the Agent ID alert types.
        $Uri = '/beta/reports/healthMonitoring/alerts'
        $Pages = 0
        $Alerts = @(
            do {
                $Response = Invoke-MgGraphRequest -Method GET -Uri $Uri -Headers @{ Prefer = 'include-unknown-enum-members' } -ErrorAction Stop
                $Response.value | Where-Object { $null -ne $_ }
                $Uri = [string]$Response.'@odata.nextLink'
                $Pages++
            } while ($Uri -and $Pages -lt 100)
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization|license') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read Microsoft Entra health monitoring alerts. Confirm the HealthMonitoringAlert.Read.All permission, a supported Microsoft Entra role such as Global Reader or Security Reader, and a Microsoft Entra ID P1 or P2 license."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $AgentAlerts = @($Alerts | Where-Object { [string]$_.alertType -in $AgentAlertTypes })
    $Active = @($AgentAlerts | Where-Object { [string]$_.state -eq 'active' } | Sort-Object { [string]$_.createdDateTime } -Descending)
    $Notes = @(
        "Read $($Alerts.Count) health monitoring alert(s) from the past 30 days: $($AgentAlerts.Count) for Agent ID sign-in failures, $($AgentAlerts.Count - $Active.Count) of those resolved."
        'An alert says that sign-in failures rose, not why. Use the sign-in logs for service principal sign-ins to find the cause.'
    )

    if ($Alerts.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No health monitoring alert of any type was returned for the past 30 days, so this run can''t tell whether the tenant gets alerts. ' +
            'Microsoft requires a non-trial Microsoft Entra ID P1 or P2 license and at least 100 monthly active users. Check Entra ID > Monitoring & health > Health.'
        )
        return $null
    }

    if ($Active.Count -eq 0) {
        Add-MtTestResultDetail -Result (@('Well done. No Agent ID sign-in failure alert is active.') + $Notes -join "`n`n")
        return $true
    }

    $Rows = @($Active | Select-Object @{ n = 'Alert ID'; e = { [string]$_.id } },
        @{ n = 'Type'; e = { if ([string]$_.alertType -eq 'agentIdAutonomousSignInFailure') { 'Autonomous sign-ins' } else { 'Interactive sign-ins' } } },
        @{ n = 'Created'; e = { [string]$_.createdDateTime } },
        @{ n = 'Impacted'; e = { @($_.enrichment.impacts | Where-Object { $null -ne $_ } | ForEach-Object { "$($_.impactedCount) $($_.resourceType)" }) -join ', ' } })

    $Result = @(
        "Found $($Active.Count) active Agent ID sign-in failure alert(s) in Microsoft Entra health monitoring."
        $Rows | ConvertTo-AIGovMarkdownTable -Property 'Alert ID', 'Type', 'Created', 'Impacted'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
