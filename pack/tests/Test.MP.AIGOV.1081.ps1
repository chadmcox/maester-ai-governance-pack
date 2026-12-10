function Test-MPAIGOV1081 {
    <#
    .SYNOPSIS
    Finds agent users you haven't approved as needing a user account.
    .DESCRIPTION
    An agent user is a second account that can hold licenses, a mailbox and group memberships. Create one only when
    the agent needs a user object. Reads users/microsoft.graph.agentUser (v1.0).

    An agent user fails when neither its object ID nor its userPrincipalName matches an entry in
    AIGOV.ApprovedAgentUsers (wildcards allowed). With no approved list the test skips and lists the agent users.
    An agent user with no parent agent identity is MT.1201.
    .EXAMPLE
    Test-MPAIGOV1081
    .LINK
    https://learn.microsoft.com/graph/api/resources/agentuser?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1081',
        Title        = 'Agent users should exist only where a user account is needed',
        Product      = 'entra',
        Feature      = 'agent-identities',
        Area         = 'ai',
        ResourceType = 'User',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:AC-2',
        Permission   = 'Graph:Application:User.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.ApprovedAgentUsers')]
        [string[]]$ApprovedUsers = @()
    )

    try {
        $Users = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users/microsoft.graph.agentUser' `
                -Select @('id', 'displayName', 'userPrincipalName', 'accountEnabled', 'assignedLicenses') | Where-Object { $_ -and $_.id })
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Couldn't read agent users (403). Confirm the User.Read.All permission before re-running this check."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($Users.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. There are no agent users.'
        return $true
    }

    $Approved = @($ApprovedUsers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $Findings = @(
        $Users | Where-Object {
            -not (Test-AIGovApproved -Value ([string]$_.id) -Approved $Approved) -and
            -not (Test-AIGovApproved -Value ([string]$_.userPrincipalName) -Approved $Approved)
        } | Select-Object @{ n = 'Agent user'; e = { [string]$_.displayName } },
            @{ n = 'User principal name'; e = { [string]$_.userPrincipalName } },
            @{ n = 'Enabled'; e = { [string]$_.accountEnabled } },
            @{ n = 'Licenses'; e = { @($_.assignedLicenses | Where-Object { $_ }).Count } }
    )

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All $($Users.Count) agent user(s) are approved."
        return $true
    }

    $Table = $Findings | Sort-Object 'Agent user' | ConvertTo-AIGovMarkdownTable -Property 'Agent user', 'User principal name', 'Enabled', 'Licenses'
    if ($Approved.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No approved list is set. Confirm why each agent needs a user account, then add the approved ones to AIGOV.ApprovedAgentUsers.'
        ) -Result "$($Users.Count) agent user(s):`n`n$Table"
        return $null
    }

    Add-MtTestResultDetail -Result "Found $($Findings.Count) of $($Users.Count) agent user(s) that aren't approved.`n`n$Table" -Severity 'Medium'
    return $false
}
