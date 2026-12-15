function Add-AIGovSpendingAudiencePolicy {
    <#
    .SYNOPSIS
    Records that a spending policy applies to an audience (a group, or 'All users').
    .DESCRIPTION
    Used by MP.AIGOV.1015 to build, per audience, the list of enabled spending policies that apply to it,
    with the services it governs and the per-user value Microsoft compares when a user is in more than one
    policy for a service: the per-user limit, or the overall policy limit when there's no per-user limit.
    Both are normalized by Get-AIGovSpendingLimit. The Audiences hashtable is updated in place.
    .EXAMPLE
    Add-AIGovSpendingAudiencePolicy -Audiences $Audiences -Key $Group.id -DisplayName $Group.displayName -Policy $Policy -Services 'cowork' -IsGroupScoped
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Audiences,

        [Parameter(Mandatory = $true)]
        [string]$Key,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$DisplayName,

        [Parameter(Mandatory = $true)]
        $Policy,

        [Parameter(Mandatory = $false)]
        [string[]]$Services = @(),

        [switch]$IsGroupScoped
    )

    if (-not $Audiences.ContainsKey($Key)) {
        $Audiences[$Key] = [pscustomobject]@{
            Key         = $Key
            DisplayName = $DisplayName
            Policies    = [System.Collections.Generic.List[pscustomobject]]::new()
        }
    }
    $PerUser = Get-AIGovSpendingLimit -Limit $Policy.perUserLimit
    $Period = Get-AIGovSpendingLimit -Limit $Policy.periodLimit
    $Effective = $PerUser
    if ($PerUser.Known -and $PerUser.Unlimited) {
        $Effective = $Period
        if ($Period.Known -and -not $Period.Unlimited) {
            $Effective = [pscustomobject]@{
                Known = $true; Unlimited = $false; Value = $Period.Value; Unit = $Period.Unit
                Text  = "$($Period.Text), the policy limit, as there's no per-user limit"
            }
        }
    }
    $Audiences[$Key].Policies.Add([pscustomobject]@{
        Id            = [string]$Policy.id
        Name          = [string]$Policy.displayName
        IsGroupScoped = [bool]$IsGroupScoped
        Services      = @($Services)
        Effective     = $Effective
        Period        = $Period
        Created       = [string]$Policy.createdDateTime
    })
}
