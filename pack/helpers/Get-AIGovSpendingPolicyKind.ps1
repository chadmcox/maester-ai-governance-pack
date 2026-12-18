function Get-AIGovSpendingPolicyKind {
    <#
    .SYNOPSIS
    Tells whether a Copilot spending policy is one of the two types the Graph Cost Management API documents.
    .DESCRIPTION
    The beta spending policy list is polymorphic: each item's @odata.type names its type. Learn documents only
    allUsersSpendingPolicy and selectedGroupsSpendingPolicy, both identity-based. Resource-based policies for
    Copilot Studio environments and agents, created in the Microsoft 365 admin center, have no documented type,
    environment list or per-agent limit in the API. Rules about users and groups must not judge any other type.

    Kind is AllUsers, SelectedGroups, Other (an @odata.type the API doesn't document) or Untyped (no
    @odata.type). Documented is $true for the first two. Type is the @odata.type without its
    #microsoft.graph. prefix. NotJudged is the shared reason a rule can't judge the policy ($null for a
    documented type), and Label is "<name> (not judged: <reason>)" for the result text.
    .EXAMPLE
    $Kind = Get-AIGovSpendingPolicyKind -Policy $Policy
    if (-not $Kind.Documented) { $NotJudged.Add($Kind.Label) }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        $Policy
    )

    $Raw = [string]$Policy.'@odata.type'
    $Type = $Raw -replace '^#?microsoft\.graph\.', ''
    $Kind = if ($Raw -match '(?i)allUsersSpendingPolicy$') {
        'AllUsers'
    } elseif ($Raw -match '(?i)selectedGroupsSpendingPolicy$') {
        'SelectedGroups'
    } elseif ([string]::IsNullOrWhiteSpace($Raw)) {
        'Untyped'
    } else {
        'Other'
    }
    $Reason = switch ($Kind) {
        'Other' { "policy type $Type isn't documented in the Graph API (possibly a Copilot Studio resource-based policy)" }
        'Untyped' { "the policy returned no @odata.type, so its type isn't known" }
        default { $null }
    }
    $Name = [string]$Policy.displayName
    if ([string]::IsNullOrWhiteSpace($Name)) { $Name = [string]$Policy.id }
    [pscustomobject]@{
        Kind       = $Kind
        Type       = $Type
        Documented = $Kind -in 'AllUsers', 'SelectedGroups'
        NotJudged  = $Reason
        Label      = if ($Reason) { "$Name (not judged: $Reason)" } else { $null }
    }
}
