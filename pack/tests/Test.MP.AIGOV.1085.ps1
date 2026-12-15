function Test-MPAIGOV1085 {
    <#
    .SYNOPSIS
    Finds agent identities that Microsoft Entra marks as out of lifecycle policy compliance and that are still enabled.
    .DESCRIPTION
    Reads GET /beta/servicePrincipals/microsoft.graph.agentIdentity with the lifecycle compliance
    properties (lifecyclePolicyComplianceState, lifecyclePolicyComplianceStateReason,
    lifecyclePolicyComplianceStateLastModifiedDateTime, lifecyclePolicyNonComplianceDisablementDateTime).
    These report whether an agent identity meets the agent identity lifecycle policy of your tenant, for
    example because nobody has attested that it is still needed.

    An agent identity fails when its state is nonCompliant and accountEnabled isn't false: the policy has
    judged it non-compliant and it can still sign in. States warning and warningNotify mean the identity is
    inside the grace period, and a nonCompliant identity that is already disabled has been dealt with by
    the policy. Both are counted in a note and don't fail.

    The properties are in Microsoft Graph beta only (added November 2026). Microsoft returns them only
    when they are selected. When no agent identity returns a state, the test skips: the properties may not
    be available in this tenant or cloud yet, or no lifecycle policy applies to any agent identity. This
    test doesn't read the lifecycle policy itself, so it can't say whether a policy exists or what it
    does when an identity is non-compliant.

    Agent identity blueprint principals have the same properties and aren't read here.
    .EXAMPLE
    Test-MPAIGOV1085
    .LINK
    https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta
    .LINK
    https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-beta
    .LINK
    https://learn.microsoft.com/graph/whats-new-overview#november-2026-new-in-preview-only
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1085',
        Title        = 'Agent identities that fail the lifecycle policy should not stay enabled',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Permission   = 'Graph:Application:AgentIdentity.Read.All',
        Service      = 'Graph',
        Tag          = ('AIGOV.Lifecycle', 'AIGOV.IdentityOwnership'),
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading agent identities with their lifecycle compliance state.'
        $Identities = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' `
                -Select @('id', 'displayName', 'accountEnabled', 'lifecyclePolicyComplianceState', 'lifecyclePolicyComplianceStateReason',
                'lifecyclePolicyComplianceStateLastModifiedDateTime', 'lifecyclePolicyNonComplianceDisablementDateTime') |
                Where-Object { $null -ne $_ }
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

    if ($Identities.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No agent identities were found.'
        return $true
    }

    $WithState = @($Identities | Where-Object { [string]$_.lifecyclePolicyComplianceState })
    if ($WithState.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "None of the $($Identities.Count) agent identities returned a lifecycle compliance state. The properties are Microsoft Graph beta only and may not be available in this tenant or cloud yet, or no lifecycle policy applies to an agent identity."
        return $null
    }

    $NonCompliant = @($WithState | Where-Object { [string]$_.lifecyclePolicyComplianceState -eq 'nonCompliant' })
    $Findings = @($NonCompliant | Where-Object { $_.accountEnabled -ne $false } | Sort-Object displayName |
            Select-Object @{ n = 'Agent identity'; e = { [string]$_.displayName } },
            @{ n = 'Object ID'; e = { [string]$_.id } },
            @{ n = 'Reason'; e = { [string]$_.lifecyclePolicyComplianceStateReason } },
            @{ n = 'Since'; e = { [string]$_.lifecyclePolicyComplianceStateLastModifiedDateTime } },
            @{ n = 'Disabled by policy on'; e = { [string]$_.lifecyclePolicyNonComplianceDisablementDateTime } })

    $InGrace = @($WithState | Where-Object { [string]$_.lifecyclePolicyComplianceState -in @('warning', 'warningNotify') })
    $Notes = @(
        if ($InGrace.Count -gt 0) { "$($InGrace.Count) agent identit(ies) are in the warning period and aren't counted as findings." }
        if ($NonCompliant.Count -gt $Findings.Count) { "$($NonCompliant.Count - $Findings.Count) non-compliant agent identit(ies) are already disabled and aren't counted as findings." }
        if ($WithState.Count -lt $Identities.Count) { "$($Identities.Count - $WithState.Count) agent identit(ies) returned no compliance state and weren't judged." }
    )

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result (@("Well done. None of the $($WithState.Count) agent identit(ies) with a lifecycle compliance state is non-compliant and still enabled.") + $Notes -join "`n`n")
        return $true
    }

    # The disablement date records when the policy disabled an identity, so it's empty for one that was never disabled.
    $Columns = @('Agent identity', 'Object ID', 'Reason', 'Since')
    if (@($Findings | Where-Object { $_.'Disabled by policy on' }).Count -gt 0) { $Columns += 'Disabled by policy on' }

    $Result = @(
        "Found $($Findings.Count) enabled agent identit(ies) that the lifecycle policy marks non-compliant. Attest each one that is still needed, or disable it."
        $Findings | ConvertTo-AIGovMarkdownTable -Property $Columns
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
