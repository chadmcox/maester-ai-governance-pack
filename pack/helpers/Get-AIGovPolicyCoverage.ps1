function Get-AIGovPolicyCoverage {
    <#
    .SYNOPSIS
    Finds which subscriptions have an Azure Policy assignment of given built-in definitions.
    .DESCRIPTION
    For each subscription that holds one of the accounts, reads GET /subscriptions/{id}/providers/
    Microsoft.Authorization/policyAssignments (api-version 2023-04-01), which includes assignments
    inherited from management groups. An assignment counts as covering the subscription when it:

    - names one of the definitions, directly or inside an initiative (policySetDefinition);
    - applies to the whole subscription: its scope is the subscription or a management group, not a
      resource group or resource inside the subscription;
    - doesn't list the subscription in notScopes;
    - isn't in DoNotEnforce mode and doesn't set its effect parameter to Disabled.

    For an initiative, the initiative is read once and its policyDefinitions are searched. A parameter
    that disables the policy inside an initiative isn't evaluated. Policy exemptions aren't read.

    Returns one row per subscription: Subscription, Accounts (names), Covered, Assignments (the
    assignments that cover it, with the effect parameter) and ReadError. ReadError is 'no access' when
    Azure Resource Manager answered 401 or 403. Used by MP.AIGOV.1083 and 1084.
    .PARAMETER DefinitionId
    One or more built-in policy definition GUIDs. An assignment of any of them counts.
    .PARAMETER Account
    Accounts from Get-AIGovAzureAiAccount (name, subscriptionId).
    .EXAMPLE
    Get-AIGovPolicyCoverage -DefinitionId '85455646-5d02-433e-a42d-265151140427' -Account $Accounts
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$DefinitionId,

        [Parameter(Mandatory = $true)]
        [object[]]$Account
    )

    $ApiVersion = '2023-04-01'
    $Wanted = @($DefinitionId | ForEach-Object { $_.Trim().ToLowerInvariant() })
    # Initiative id -> the lowercase definition ids inside it, or $null when it couldn't be read.
    $SetCache = @{}

    foreach ($Group in @($Account | Group-Object -Property { [string]$_.subscriptionId })) {
        $Sub = [string]$Group.Name
        $Names = @($Group.Group | ForEach-Object { [string]$_.name })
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

        $Covering = @(
            foreach ($Assignment in $Assignments) {
                $Properties = $Assignment.properties
                if ([string]$Properties.enforcementMode -eq 'DoNotEnforce') { continue }
                $Effect = [string]$Properties.parameters.effect.value
                if ($Effect -eq 'Disabled') { continue }
                # Only a subscription or management group scope covers the whole subscription.
                if (([string]$Properties.scope).TrimEnd('/') -match "(?i)^/subscriptions/$([regex]::Escape($Sub))/.") { continue }
                if (@($Properties.notScopes) -contains "/subscriptions/$Sub") { continue }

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
                                , @($Set.properties.policyDefinitions | ForEach-Object { ([string]$_.policyDefinitionId).ToLowerInvariant() })
                            }
                        } catch {
                            Write-Verbose "Couldn't read the initiative ${DefinitionRef}: $($_.Exception.Message)"
                            $null
                        }
                    }
                    if ($null -eq $SetCache[$Ref]) {
                        $Unreadable.Add(($DefinitionRef -split '/')[-1])
                    } else {
                        $InSet = @($Wanted | Where-Object { $SetCache[$Ref] -contains "/providers/microsoft.authorization/policydefinitions/$_" })
                    }
                }

                if ($Direct.Count -gt 0 -or $InSet.Count -gt 0) {
                    $Label = if ([string]$Properties.displayName) { [string]$Properties.displayName } else { [string]$Assignment.name }
                    $EffectLabel = if ($Effect) { $Effect } else { 'default effect' }
                    $Via = if ($InSet.Count -gt 0) { ', in an initiative' } else { '' }
                    "$Label ($EffectLabel$Via)"
                }
            }
        )

        if ($Covering.Count -eq 0 -and -not $ReadError -and $Unreadable.Count -gt 0) {
            $ReadError = "couldn't read initiative(s): $(@($Unreadable | Select-Object -Unique) -join ', ')"
        }

        $Group | Select-Object @{ n = 'Subscription'; e = { $Sub } }, @{ n = 'Accounts'; e = { $Names } },
            @{ n = 'Covered'; e = { $Covering.Count -gt 0 } }, @{ n = 'Assignments'; e = { $Covering } },
            @{ n = 'ReadError'; e = { $ReadError } }
    }
}
