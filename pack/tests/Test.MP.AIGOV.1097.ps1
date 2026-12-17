function Test-MPAIGOV1097 {
    <#
    .SYNOPSIS
    Finds enabled agent identities that carry no custom security attribute.
    .DESCRIPTION
    Reads GET /servicePrincipals/microsoft.graph.agentIdentity (v1.0) with id, displayName, accountEnabled
    and customSecurityAttributes. Microsoft returns customSecurityAttributes only when it is selected.

    Custom security attributes (for example an approval status or a sensitivity tier) let Conditional Access
    filter agent identities by classification. Without them, a policy can only target all agent identities,
    single object IDs or blueprints, so a new or unvetted agent identity gets the same treatment as an
    approved one. This is the Zero Trust Assessment check "Custom security attributes for agent identities
    are present".

    An enabled agent identity fails (Low) when it has no custom security attribute. When
    AIGOV.AgentAttributeSet names an attribute set, only attributes in that set count.

    Microsoft Graph returns customSecurityAttributes as null both when nothing is assigned and when the
    caller can't read attributes. Reading them needs CustomSecAttributeAssignment.Read.All, and a signed-in
    user also needs the Attribute Assignment Reader role, which Global Administrator doesn't have by
    default. So the test fails identities only when at least one agent identity returns a counted
    attribute, which shows the read works. When none does, it skips and explains both causes.
    .EXAMPLE
    Test-MPAIGOV1097
    .LINK
    https://learn.microsoft.com/security/zero-trust/assessment/ai-pillar
    .LINK
    https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/custom-security-attributes-examples
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1097',
        Title        = 'Enabled agent identities should carry a custom security attribute',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:AC-16',
        Permission   = ('Graph:Scope:Application.Read.All', 'Graph:Scope:AgentIdentity.Read.All', 'Graph:Scope:CustomSecAttributeAssignment.Read.All', 'Graph:Role:Attribute Assignment Reader | Graph:Role:Attribute Assignment Administrator'),
        Service      = 'Graph',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.AgentAttributeSet')]
        [string]$AttributeSet = ''
    )

    $RoleText = 'Reading custom security attributes needs CustomSecAttributeAssignment.Read.All, and a signed-in user also needs the Attribute Assignment Reader role (Global Administrator doesn''t have it by default).'

    try {
        Write-Verbose 'Reading agent identities with their custom security attributes.'
        $Identities = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals/microsoft.graph.agentIdentity' `
                -Select @('id', 'displayName', 'accountEnabled', 'customSecurityAttributes') |
                Where-Object { $_ -and $_.id }
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (
                "Couldn't read agent identities (403). Confirm the AgentIdentity.Read.All and CustomSecAttributeAssignment.Read.All permissions, and for a signed-in user the Attribute Assignment Reader role, before re-running this check."
            )
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($Identities.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No agent identities were found, so there is nothing to classify.'
        return $null
    }

    $Enabled = @($Identities | Where-Object { $_.accountEnabled -ne $false })
    if ($Enabled.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "None of the $($Identities.Count) agent identities is enabled, so there is nothing to classify."
        return $null
    }

    # customSecurityAttributes holds one entry per attribute set. Each set holds its attributes plus
    # '@odata.type' annotations, so only names without '@' are attributes.
    $GetEntries = {
        param($Value)
        if ($null -eq $Value) { return }
        if ($Value -is [System.Collections.IDictionary]) {
            foreach ($Key in $Value.Keys) { [pscustomobject]@{ Name = [string]$Key; Value = $Value[$Key] } }
        } elseif ($Value -is [System.Management.Automation.PSCustomObject]) {
            foreach ($Property in $Value.PSObject.Properties) { [pscustomobject]@{ Name = $Property.Name; Value = $Property.Value } }
        }
    }
    $SetFilter = ([string]$AttributeSet).Trim()

    $Rows = @(
        foreach ($Identity in $Identities) {
            $Sets = @(
                foreach ($Set in (& $GetEntries $Identity.customSecurityAttributes)) {
                    if ($Set.Name.Contains('@')) { continue }
                    if (@(& $GetEntries $Set.Value | Where-Object { -not $_.Name.Contains('@') }).Count -gt 0) { $Set.Name }
                }
            )
            [pscustomobject]@{
                Identity = $Identity
                Enabled  = $Identity.accountEnabled -ne $false
                Sets     = $Sets
                Counted  = @(if ($SetFilter) { $Sets | Where-Object { $_ -eq $SetFilter } } else { $Sets })
            }
        }
    )

    $Scope = if ($SetFilter) { " in the attribute set '$(ConvertTo-AIGovMarkdownCell -Text $SetFilter)'" } else { '' }
    $SetCounts = @($Rows | ForEach-Object { $_.Sets } | Group-Object | Sort-Object Name |
            ForEach-Object { "$(ConvertTo-AIGovMarkdownCell -Text $_.Name) ($($_.Count))" })
    $SetSummary = if ($SetCounts.Count -gt 0) { "Attribute sets assigned to agent identities: $($SetCounts -join ', ')." } else { '' }

    $Classified = @($Rows | Where-Object { $_.Counted.Count -gt 0 })
    if ($Classified.Count -eq 0) {
        $Reason = if ($SetFilter -and $SetCounts.Count -gt 0) {
            "None of the $($Identities.Count) agent identities returned an attribute$Scope. $SetSummary Check the AIGOV.AgentAttributeSet value, and that the reading account can read that attribute set."
        } else {
            "None of the $($Identities.Count) agent identities returned a custom security attribute. Microsoft Graph returns the same empty value when no attribute is assigned and when the caller can't read attributes, so this test can't tell them apart. $RoleText If the read works, no agent identity is classified yet: define an attribute set and assign it to your agent identities."
        }
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason $Reason
        return $null
    }

    $Disabled = $Identities.Count - $Enabled.Count
    $Notes = @(
        @(
            $SetSummary
            if ($Disabled -gt 0) { "$Disabled disabled agent identit(ies) aren't judged." }
        ) | Where-Object { $_ }
    )

    $Missing = @($Rows | Where-Object { $_.Enabled -and $_.Counted.Count -eq 0 } | Sort-Object { [string]$_.Identity.displayName })
    if ($Missing.Count -eq 0) {
        Add-MtTestResultDetail -Result (@("Well done. All $($Enabled.Count) enabled agent identit(ies) have a custom security attribute$Scope.") + $Notes -join "`n`n")
        return $true
    }

    $MaxRows = 50
    $Columns = @('Agent identity', 'Object ID')
    if ($SetFilter) { $Columns += 'Other attribute sets' }
    $Table = $Missing | Select-Object -First $MaxRows |
        Select-Object @{ n = 'Agent identity'; e = { [string]$_.Identity.displayName } },
        @{ n = 'Object ID'; e = { [string]$_.Identity.id } },
        @{ n = 'Other attribute sets'; e = { $_.Sets -join ', ' } } |
        ConvertTo-AIGovMarkdownTable -Property $Columns

    $Result = @(
        "Found $($Missing.Count) of $($Enabled.Count) enabled agent identit(ies) with no custom security attribute$Scope. Conditional Access can't tell them apart from classified agents. Assign each one an attribute, for example an approval status."
        $Table
        if ($Missing.Count -gt $MaxRows) { "Showing the first $MaxRows of $($Missing.Count)." }
        "An attribute in a set the reading account can't read looks the same as no attribute. Assign the Attribute Assignment Reader role at tenant scope, or confirm each listed identity in the Microsoft Entra admin center."
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
