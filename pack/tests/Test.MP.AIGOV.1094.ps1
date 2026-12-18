function Test-MPAIGOV1094 {
    <#
    .SYNOPSIS
    Finds Copilot spending policies that have sprawled, have generic names, are pilots past their end date, mix
    agent and developer services with productivity services, or govern a service you haven't approved.
    .DESCRIPTION
    Reads every spendingPolicy (beta Cost Management API, displayName, status and createdDateTime) and, for
    enabled policies, its serviceSettings. A small set of standard, well-named tiers is easier to govern,
    forecast and charge back than one policy per team or pilot. It reports:
      - Medium: an enabled policy governs a service in SeparateServices (default `code`) together with any
                other service. Agent and developer services should be in their own policy, so their cost can
                be tracked and capped on its own.
      - Medium: an enabled policy governs a service that matches no entry in ApprovedServices (default
                `cowork`, `workIQ` and `code`; wildcards allowed; empty turns the rule off). With Auto-apply
                new services on, which is the default, Microsoft adds newly supported services and agents to
                the policy, so users can reach and spend on them before anyone reviews them. The toggle itself
                has no read API; this rule finds its effect.
      - Low:    there are more than MaxPolicies policies (default 15). Consolidate them into tiers.
      - Low:    a policy has a generic or placeholder name (the shared unclear-name rule plus
                AIGOV.PlaceholderNamePatterns), or, when AIGOV.SpendingPolicyNamePatterns is set, a name that
                matches none of its patterns.
      - Low:    an enabled policy whose name says it is a pilot, trial or POC was created more than
                MaxPilotDays ago (default 90; 0 turns this off).
    Microsoft allows only letters, digits and spaces in a policy name (10 to 64 characters), so a convention
    such as "Cowork Standard 20K Finance" works and one with dashes doesn't. A policy whose services or
    creation date can't be read leaves the check partial: it never passes on data it couldn't read.

    Every rule applies to any policy type when the property it needs is returned. Copilot Studio isn't
    governed through a serviceId in an identity-based policy: Microsoft governs it with resource-based
    policies for environments or agents, which keep it apart from productivity policies by design. A policy
    whose @odata.type the API doesn't document (possibly such a resource-based policy) and that returns no
    enabled service, no creation date or no name isn't failed or read as partial for that: the rule is
    listed as not judged for it. When such policies are the only ones and nothing is found, the check skips
    as partial.
    .PARAMETER MaxPolicies
    The most spending policies before the tenant is asked to consolidate them.
    .PARAMETER NamePatterns
    Regular expressions for your naming convention. Empty turns the convention rule off.
    .PARAMETER PlaceholderPatterns
    Regular expressions for placeholder names, on top of the shared unclear-name rule.
    .PARAMETER MaxPilotDays
    Days a pilot policy may stay enabled. 0 turns the rule off.
    .PARAMETER SeparateServices
    Spending-policy service IDs that should be governed in a policy of their own.
    .PARAMETER ApprovedServices
    Spending-policy service IDs you've reviewed and allow in a policy. Wildcards allowed. Empty turns the rule off.
    .EXAMPLE
    Test-MPAIGOV1094
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy
    .LINK
    https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicyservicesetting
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1094',
        Title        = 'Spending policies should be a small set of named tiers that keep agent services separate',
        Product      = 'entra',
        Feature      = 'cost-management',
        Area         = 'ai',
        ResourceType = 'Tenant',
        Permission   = 'Graph:Scope:CopilotCostManagement-Policy.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Cost',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'AIGOV.MaxSpendingPolicies')]
        [ValidateRange(1, 1000)]
        [int] $MaxPolicies = 15,

        [MaesterParameter(Setting = 'AIGOV.SpendingPolicyNamePatterns')]
        [string[]] $NamePatterns = @(),

        [MaesterParameter(Setting = 'AIGOV.PlaceholderNamePatterns')]
        [string[]] $PlaceholderPatterns = @('^test', '^demo', 'copy of', '^draft', '^untitled', '^new agent$', '^my agent$'),

        [MaesterParameter(Setting = 'AIGOV.MaxPilotPolicyDays')]
        [ValidateRange(0, 3650)]
        [int] $MaxPilotDays = 90,

        [MaesterParameter(Setting = 'AIGOV.SeparateSpendingServices')]
        [string[]] $SeparateServices = @('code'),

        [MaesterParameter(Setting = 'AIGOV.ApprovedSpendingServices')]
        [string[]] $ApprovedServices = @('cowork', 'workIQ', 'code')
    )

    try {
        Write-Verbose 'Reading Copilot spending policies.'
        $Policies = @(
            Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'copilot/costManagement/spendingPolicies' `
                -Select @('id', 'displayName', 'status', 'createdDateTime')
        )
    } catch {
        $ErrorRecord = $_
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovCostManagementSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    if ($Policies.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No Copilot spending policies were found in the tenant.'
        return $true
    }

    $NamePatterns = @($NamePatterns | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $PlaceholderPatterns = @($PlaceholderPatterns | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $SeparateServices = @($SeparateServices | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $ApprovedServices = @($ApprovedServices | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $PilotPattern = '(?i)\b(pilot|trial|poc|proof of concept)\b'
    $PilotCutoff = [datetime]::UtcNow.AddDays(-$MaxPilotDays)

    $Findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $Unread = [System.Collections.Generic.List[string]]::new()
    $NameFix = 'Name it by purpose, tier, allowance and owner, for example "Cowork Standard 20K Finance". Names allow only letters, digits and spaces.'

    if ($Policies.Count -gt $MaxPolicies) {
        $Findings.Add([pscustomobject]@{
                Policy = "All $($Policies.Count) policies"; Severity = 'Low'; Check = "More than $MaxPolicies spending policies"
                Fix    = 'Consolidate pilots and one-off team policies into a few standard tiers, such as Light, Standard and Power, each with a set per-user allowance.'
            })
    }

    $Enabled = 0
    $Documented = 0
    $NotJudged = [System.Collections.Generic.List[string]]::new()
    foreach ($Policy in $Policies) {
        $Name = [string]$Policy.displayName
        $Shown = if ([string]::IsNullOrWhiteSpace($Name)) { [string]$Policy.id } else { $Name }
        $Kind = Get-AIGovSpendingPolicyKind -Policy $Policy
        if ($Kind.Documented) { $Documented++ }

        if (-not $Kind.Documented -and [string]::IsNullOrWhiteSpace($Name)) {
            $NotJudged.Add("$Shown name (not judged: $($Kind.NotJudged))")
        } elseif ((Test-AIGovUnclearName -Name $Name) -or @($PlaceholderPatterns | Where-Object { $Name -match $_ }).Count -gt 0) {
            $Findings.Add([pscustomobject]@{ Policy = $Shown; Severity = 'Low'; Check = 'Generic or placeholder name'; Fix = $NameFix })
        } elseif ($NamePatterns.Count -gt 0 -and @($NamePatterns | Where-Object { $Name -match $_ }).Count -eq 0) {
            $Findings.Add([pscustomobject]@{ Policy = $Shown; Severity = 'Low'; Check = 'Name does not follow the naming convention in AIGOV.SpendingPolicyNamePatterns'; Fix = $NameFix })
        }

        if ([string]$Policy.status -ne 'enabled') { continue }
        $Enabled++

        if ($MaxPilotDays -gt 0 -and $Name -match $PilotPattern) {
            $Created = ConvertTo-AIGovUtcDate -Value $Policy.createdDateTime
            if ($null -eq $Created -and -not $Kind.Documented) {
                $NotJudged.Add("$Shown created date (not judged: $($Kind.NotJudged))")
            } elseif ($null -eq $Created) {
                $Unread.Add("$Shown (created date)")
            } elseif ($Created -lt $PilotCutoff) {
                $Findings.Add([pscustomobject]@{
                        Policy = $Shown; Severity = 'Low'; Check = "Pilot created $($Created.ToString('yyyy-MM-dd')) is still enabled after $MaxPilotDays days"
                        Fix    = 'Close the pilot on its end date: move its users to a standard tier, or disable the policy.'
                    })
            }
        }

        if ($SeparateServices.Count -eq 0 -and $ApprovedServices.Count -eq 0) { continue }
        try {
            $Services = @(
                Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri "copilot/costManagement/spendingPolicies/$($Policy.id)/serviceSettings" |
                    Where-Object { [string]$_.state -eq 'enabled' -and $_.serviceId } | ForEach-Object { [string]$_.serviceId }
            )
        } catch {
            Write-Verbose "Couldn't read serviceSettings for spending policy $($Policy.id): $($_.Exception.Message)"
            if ($Kind.Documented) { $Unread.Add("$Shown (services)") } else { $NotJudged.Add("$Shown services (not judged: $($Kind.NotJudged))") }
            continue
        }
        # Learn says at least one service must stay enabled, so none returned means the read was incomplete.
        # That is documented for the identity-based types only; a resource-based policy may have no services.
        if ($Services.Count -eq 0) {
            if ($Kind.Documented) { $Unread.Add("$Shown (services)") } else { $NotJudged.Add("$Shown services (not judged: $($Kind.NotJudged))") }
            continue
        }
        if ($ApprovedServices.Count -gt 0) {
            $Unapproved = @($Services | Where-Object { -not (Test-AIGovApproved -Value $_ -Approved $ApprovedServices) } | Sort-Object -Unique)
            if ($Unapproved.Count -gt 0) {
                $Findings.Add([pscustomobject]@{
                        Policy = $Shown; Severity = 'Medium'; Check = "Governs service(s) not on the approved list: $($Unapproved -join ', ')"
                        Fix    = 'Review each service. Add the ones you approve to AIGOV.ApprovedSpendingServices; turn the rest off in the policy. Turn off Auto-apply new services on policies whose services should be reviewed first.'
                    })
            }
        }
        if ($SeparateServices.Count -eq 0) { continue }
        $Separate = @($Services | Where-Object { $SeparateServices -contains $_ } | Sort-Object -Unique)
        $Others = @($Services | Where-Object { $SeparateServices -notcontains $_ } | Sort-Object -Unique)
        if ($Separate.Count -gt 0 -and $Others.Count -gt 0) {
            $Findings.Add([pscustomobject]@{
                    Policy = $Shown; Severity = 'Medium'; Check = "Governs $($Separate -join ', ') together with $($Others -join ', ')"
                    Fix    = 'Move agent and developer services into a policy of their own, so their cost can be tracked and capped separately.'
                })
        }
    }

    $UnreadText = ''
    if ($Unread.Count -gt 0) {
        $UnreadText = " $($Unread.Count) item(s) couldn't be read and aren't reflected in this result: $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join ', ')."
    }
    if ($NotJudged.Count -gt 0) {
        $UnreadText += " $($NotJudged.Count) rule(s) weren't judged for policies of an undocumented type: $(($NotJudged | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')."
    }
    $Summary = " $($Policies.Count) policy(ies), $Enabled enabled; limit $MaxPolicies."

    if ($Findings.Count -eq 0 -and ($Unread.Count -gt 0 -or ($NotJudged.Count -gt 0 -and $Documented -eq 0))) {
        # A check never passes on data it couldn't read, or on policies it couldn't judge when that's all there is.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Partial check: nothing was found in what could be read, but not everything could be read.$Summary$UnreadText"
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. Spending policies are few, clearly named, have no overdue pilots, keep agent and developer services separate and govern only approved services.$Summary$UnreadText"
        return $true
    }

    $Rank = @{ High = 0; Medium = 1; Low = 2 }
    $Ordered = @($Findings | Sort-Object @{ Expression = { $Rank[$_.Severity] } }, Policy)
    $Result = "Found $($Findings.Count) spending policy structure problem(s).$Summary$UnreadText"
    $Result += "`n`n| Policy | Severity | Check | Fix |"
    $Result += "`n| --- | --- | --- | --- |"
    foreach ($Item in $Ordered) {
        $Result += "`n| $(ConvertTo-AIGovMarkdownCell -Text $Item.Policy) | $($Item.Severity) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Check) | $(ConvertTo-AIGovMarkdownCell -Text $Item.Fix) |"
    }

    Add-MtTestResultDetail -Result $Result -Severity $Ordered[0].Severity
    return $false
}
