function Get-AIGovPolicyCoverage {
    <#
    .SYNOPSIS
    Finds which accounts are covered by an Azure Policy assignment of given built-in definitions.
    .DESCRIPTION
    For each subscription that holds one of the accounts, reads GET /subscriptions/{id}/providers/
    Microsoft.Authorization/policyAssignments (api-version 2023-04-01), which includes assignments
    inherited from management groups and assignments on resource groups and resources inside the
    subscription. An assignment counts as covering an account when it:

    - names one of the definitions, directly or inside an initiative (policySetDefinition);
    - applies to the whole account: its scope is a management group, the subscription, the account's
      resource group or the account itself, not a project or other child of the account;
    - doesn't exclude the account, its resource group or its subscription in notScopes (an exclusion
      inside the account makes the account unknown);
    - isn't in DoNotEnforce mode and doesn't set its effect to Disabled, by parameter or by a policyEffect
      override (including an override that names the definition's reference id in an initiative).

    An assignment with resourceSelectors, or a Disabled override limited by location, applies to only some
    resources. It doesn't cover, and when nothing else does, the account is reported as unknown
    (ReadError) rather than covered or uncovered.

    For an initiative, the initiative is read once and its policyDefinitions are searched. A parameter
    that disables the policy inside an initiative isn't evaluated. Policy exemptions aren't read.

    Returns one row per account: Subscription, Account (name), Covered, Assignments (the
    assignments that cover it, with the effect parameter) and ReadError. ReadError is 'no access' when
    Azure Resource Manager answered 401 or 403. Used by MP.AIGOV.1083, 1084 and 1104.
    .PARAMETER DefinitionId
    One or more built-in policy definition GUIDs. An assignment of any of them counts.
    .PARAMETER Account
    Accounts from Get-AIGovAzureAiAccount (id, name, subscriptionId).
    .PARAMETER DenyListParameter
    Definition GUID -> the name of its deny-list parameter. A direct assignment of that definition with
    an empty list restricts nothing and doesn't count. Not applied inside initiatives.
    .EXAMPLE
    Get-AIGovPolicyCoverage -DefinitionId '85455646-5d02-433e-a42d-265151140427' -Account $Accounts
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$DefinitionId,

        [Parameter(Mandatory = $true)]
        [object[]]$Account,

        [hashtable]$DenyListParameter = @{}
    )

    $ApiVersion = '2023-04-01'
    $Wanted = @($DefinitionId | ForEach-Object { $_.Trim().ToLowerInvariant() })
    # Initiative id -> its definitions (lowercase Id and Ref), or $null when it couldn't be read.
    $SetCache = @{}

    foreach ($Group in @($Account | Group-Object -Property { [string]$_.subscriptionId })) {
        $Sub = [string]$Group.Name
        $ReadError = $null
        $Unreadable = [System.Collections.Generic.List[string]]::new()

        $Assignments = @()
        try {
            $List = Invoke-AIGovAzureList -RelativeUri "/subscriptions/$Sub/providers/Microsoft.Authorization/policyAssignments" -ApiVersion $ApiVersion
            if ($null -eq $List) { $ReadError = 'no access' } else { $Assignments = @($List) }
        } catch {
            Write-Verbose "Couldn't read the policy assignments of subscription ${Sub}: $($_.Exception.Message)"
            $ReadError = $_.Exception.Message
        }

        $Matching = @(
            foreach ($Assignment in $Assignments) {
                $Properties = $Assignment.properties
                if ([string]$Properties.enforcementMode -eq 'DoNotEnforce') { continue }
                $Effect = [string]$Properties.parameters.effect.value
                # An override without selectors replaces the effect for the whole assignment.
                $EffectOverrides = @($Properties.overrides | Where-Object { [string]$_.kind -eq 'policyEffect' })
                foreach ($Override in $EffectOverrides) {
                    if (@($Override.selectors | Where-Object { $_ }).Count -eq 0) { $Effect = [string]$Override.value }
                }
                if ($Effect -eq 'Disabled') { continue }
                $DefinitionRef = [string]$Properties.policyDefinitionId
                $Ref = $DefinitionRef.ToLowerInvariant()
                $Direct = @($Wanted | Where-Object { $Ref.EndsWith("/policydefinitions/$_") })
                $InSet = @()
                if ($Direct.Count -eq 0 -and $Ref -match '/policysetdefinitions/') {
                    if (-not $SetCache.ContainsKey($Ref)) {
                        $SetCache[$Ref] = try {
                            $Set = Invoke-MtAzureRequest -RelativeUri $DefinitionRef -ApiVersion $ApiVersion
                            # An error body has no 'properties': treat the initiative as unread.
                            if ($null -eq $Set.properties) { $null } else {
                                , @($Set.properties.policyDefinitions | ForEach-Object {
                                        @{ Id = ([string]$_.policyDefinitionId).ToLowerInvariant(); Ref = [string]$_.policyDefinitionReferenceId }
                                    })
                            }
                        } catch {
                            Write-Verbose "Couldn't read the initiative ${DefinitionRef}: $($_.Exception.Message)"
                            $null
                        }
                    }
                    if ($null -eq $SetCache[$Ref]) {
                        $Unreadable.Add(($DefinitionRef -split '/')[-1])
                    } else {
                        $InSet = @($SetCache[$Ref] | Where-Object { @($Wanted | ForEach-Object { "/providers/microsoft.authorization/policydefinitions/$_" }) -contains $_.Id })
                    }
                }

                if ($Direct.Count -gt 0 -or $InSet.Count -gt 0) {
                    $Label = if ([string]$Properties.displayName) { [string]$Properties.displayName } else { [string]$Assignment.name }

                    # Disabled overrides with selectors: by reference id inside an initiative, or by location.
                    $Narrowed = @($Properties.resourceSelectors | Where-Object { @($_.selectors | Where-Object { $_ }).Count -gt 0 }).Count -gt 0
                    foreach ($Override in $EffectOverrides) {
                        $Selectors = @($Override.selectors | Where-Object { $_ })
                        if ($Selectors.Count -eq 0 -or [string]$Override.value -ne 'Disabled') { continue }
                        if (@($Selectors | Where-Object { [string]$_.kind -ne 'policyDefinitionReferenceId' }).Count -gt 0) {
                            $Narrowed = $true
                            continue
                        }
                        # A definition stays on unless every selector of the override names it.
                        $InSet = @($InSet | Where-Object {
                                $RefId = $_.Ref
                                @($Selectors | Where-Object { ($_.in -and $RefId -notin @($_.in)) -or ($_.notIn -and $RefId -in @($_.notIn)) }).Count -gt 0
                            })
                    }
                    if ($Direct.Count -eq 0 -and $InSet.Count -eq 0) { continue }

                    # A deny list with nothing in it restricts nothing.
                    $Restricting = @($Direct | Where-Object {
                            $ListName = [string]$DenyListParameter[$_]
                            -not $ListName -or @($Properties.parameters.$ListName.value | Where-Object { $_ }).Count -gt 0
                        })
                    if ($Restricting.Count -eq 0 -and $InSet.Count -eq 0) { continue }

                    $EffectLabel = if ($Effect) { $Effect } else { 'default effect' }
                    $Via = if ($InSet.Count -gt 0) { ', in an initiative' } else { '' }
                    @{
                        Label     = "$Label ($EffectLabel$Via)"
                        Name      = $Label
                        Scope     = ([string]$Properties.scope).TrimEnd('/')
                        NotScopes = @($Properties.notScopes | Where-Object { $_ } | ForEach-Object { ([string]$_).TrimEnd('/') })
                        Narrowed  = $Narrowed
                    }
                }
            }
        )

        foreach ($Item in $Group.Group) {
            $AccountId = [string]$Item.id
            $AccountError = $ReadError
            $Covering = [System.Collections.Generic.List[string]]::new()
            $Limited = [System.Collections.Generic.List[string]]::new()
            foreach ($Match in $Matching) {
                # A scope reaches the account when it is the account or one of its parents. Management group
                # scopes in this list are always parents of the subscription.
                if ($Match.Scope -match '(?i)^/subscriptions/' -and -not "$AccountId/".StartsWith("$($Match.Scope)/", [System.StringComparison]::OrdinalIgnoreCase)) { continue }
                if (@($Match.NotScopes | Where-Object { "$AccountId/".StartsWith("$_/", [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) { continue }
                $ExcludesInside = @($Match.NotScopes | Where-Object { "$_/".StartsWith("$AccountId/", [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
                if ($Match.Narrowed -or $ExcludesInside) { $Limited.Add($Match.Name) } else { $Covering.Add($Match.Label) }
            }

            if ($Covering.Count -eq 0 -and -not $AccountError) {
                $Reasons = @(
                    if ($Unreadable.Count -gt 0) { "couldn't read initiative(s): $(@($Unreadable | Select-Object -Unique) -join ', ')" }
                    if ($Limited.Count -gt 0) { "limited by resource selectors, a location override or an exclusion: $($Limited -join ', ')" }
                )
                if ($Reasons.Count -gt 0) { $AccountError = $Reasons -join '; ' }
            }

            $Item | Select-Object @{ n = 'Subscription'; e = { $Sub } }, @{ n = 'Account'; e = { [string]$_.name } },
                @{ n = 'Covered'; e = { $Covering.Count -gt 0 } }, @{ n = 'Assignments'; e = { @($Covering) } },
                @{ n = 'ReadError'; e = { $AccountError } }
        }
    }
}
