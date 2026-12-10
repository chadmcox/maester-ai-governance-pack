function Get-AIGovAccountRaiPolicy {
    <#
    .SYNOPSIS
    Reads the RAI policies (guardrails) of Azure OpenAI and Foundry accounts from Azure Resource Manager.
    .DESCRIPTION
    Calls GET {account}/raiPolicies for each account, following nextLink. Returns one row per account:
    Id, Account, Subscription, Policies (all of its RAI policies) and ReadError. ReadError is empty when the
    policies were read, 'no access' when Azure Resource Manager answered 401 or 403, and the error text
    for any other failure, so callers can tell "no policies" apart from "couldn't look".
    Used by MP.AIGOV.1074 and 1075. MP.AIGOV.1056 reads the same list inline.
    .PARAMETER Account
    Accounts from Get-AIGovAzureAiAccount (id, name, subscriptionId).
    .PARAMETER ApiVersion
    The ARM api-version for the call. The shape of the policies depends on it.
    .EXAMPLE
    Get-AIGovAzureAiAccount | Get-AIGovAccountRaiPolicy -ApiVersion '2026-11-15-preview'
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [object[]]$Account,

        [Parameter(Mandatory = $true)]
        [string]$ApiVersion
    )

    process {
        foreach ($Item in $Account) {
            $Policies = $null
            $ReadError = try {
                $Policies = Invoke-AIGovAzureList -RelativeUri "$($Item.id)/raiPolicies" -ApiVersion $ApiVersion
                if ($null -eq $Policies) { 'no access' }
            } catch {
                Write-Verbose "Couldn't read the RAI policies of $($Item.id): $($_.Exception.Message)"
                $_.Exception.Message
            }
            $Item | Select-Object @{ n = 'Id'; e = { $_.id } }, @{ n = 'Account'; e = { $_.name } }, @{ n = 'Subscription'; e = { $_.subscriptionId } },
                @{ n = 'Policies'; e = { @($Policies) } }, @{ n = 'ReadError'; e = { $ReadError } }
        }
    }
}
