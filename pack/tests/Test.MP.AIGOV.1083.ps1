function Test-MPAIGOV1083 {
    <#
    .SYNOPSIS
    Finds subscriptions with ACS guardrails but no Azure Policy that enforces an ACS baseline.
    .DESCRIPTION
    Reads the accounts from Azure Resource Graph, then each account's RAI policies (api-version
    2026-11-15-preview) to find accounts that have a guardrail in Agent Control Specification (ACS)
    format (properties.format = ACS). For each subscription that holds one, reads its Azure Policy
    assignments, including ones inherited from management groups. Each of those accounts passes when an
    enforced assignment of either preview built-in policy applies to it:

    - [Preview]: Microsoft Foundry Guardrails should automatically enforce an ACS policy baseline
      (9edf9b13-68ea-4cf8-8ac4-4e29ff113bdf)
    - [Preview]: Microsoft Foundry Guardrails should satisfy an ACS policy baseline without automatic
      changes (11f7e854-02de-41b2-a10e-0bad91fcea42)

    Without one, anyone who can edit a guardrail can drop a control, and nothing compares it with your
    baseline. An assignment doesn't count when it is DoNotEnforce, has its effect set to Disabled, lists
    the account in notScopes, or applies only to something inside the account. An assignment at management
    group, subscription, resource group or account scope counts. Audit counts: it reports drift.
    Policy exemptions aren't read. This test doesn't read which baseline the assignment points at.

    No visible account skips; no ACS guardrail is a pass. Skips when no account's RAI policies can be read.
    .EXAMPLE
    Test-MPAIGOV1083
    .LINK
    https://learn.microsoft.com/azure/ai-services/policy-reference#foundry-tools
    .LINK
    https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure
    .LINK
    https://learn.microsoft.com/security/benchmark/azure/mcsb-v2-artificial-intelligence-security
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1083',
        Title        = 'Subscriptions with Foundry ACS guardrails should assign an ACS baseline Azure Policy',
        Product      = 'azure',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'AzureResource',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:CM-6',
        Permission   = 'Azure:Role:Reader',
        Service      = 'Azure',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $ApiVersion = '2026-11-15-preview'
    # Built-in definitions, both preview: enforce the baseline automatically, or only check it.
    $DefinitionIds = @('9edf9b13-68ea-4cf8-8ac4-4e29ff113bdf', '11f7e854-02de-41b2-a10e-0bad91fcea42')

    try {
        $Accounts = @(Get-AIGovAzureAiAccount)
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for AI accounts." -SkippedError $_
        return $null
    }
    if ($Accounts.Count -eq 0) {
        # Resource Graph returns nothing, not an error, without Reader.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No Azure OpenAI or Azure AI Services account is visible to Maester, so nothing was checked. An identity without Reader on the subscriptions sees none.'
        return $null
    }

    $AccountRows = @(Get-AIGovAccountRaiPolicy -Account $Accounts -ApiVersion $ApiVersion)
    $Read = @($AccountRows | Where-Object { -not $_.ReadError })
    $Unread = @($AccountRows | Where-Object ReadError)
    if ($Read.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't read the RAI policies of any of the $($Unread.Count) AI account(s). Maester needs Reader on those subscriptions, and the region must support api-version $ApiVersion."
        return $null
    }

    # Accounts that have at least one ACS-format guardrail.
    $AcsAccountIds = @($Read | Where-Object { @($_.Policies | Where-Object { [string]$_.properties.format -eq 'ACS' }).Count -gt 0 } | ForEach-Object { $_.Id })
    $AcsAccounts = @($Accounts | Where-Object { $_.id -in $AcsAccountIds })
    $Notes = @(
        if ($Unread.Count -gt 0) { "Couldn't read the RAI policies of $($Unread.Count) account(s): $(@($Unread.Account) -join ', '). Those accounts may have ACS guardrails that aren't counted." }
        'Both policy definitions are in preview and may not be offered in every region or cloud. The test doesn''t read which baseline an assignment points at, or Azure Policy exemptions.'
    )
    if ($AcsAccounts.Count -eq 0 -and $Unread.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@('Partial check: no ACS guardrail was found in the accounts that could be read, but not every account could be read.') + @($Notes)) -join ' '
        )
        return $null
    }
    if ($AcsAccounts.Count -eq 0) {
        Add-MtTestResultDetail -Result (@("No RAI policy in $($Read.Count) AI account(s) is in ACS format, so there is no baseline to enforce.") + $Notes -join "`n`n")
        return $true
    }

    $Coverage = @(Get-AIGovPolicyCoverage -DefinitionId $DefinitionIds -Account $AcsAccounts)
    $Checked = @($Coverage | Where-Object { -not $_.ReadError })
    $CouldntRead = @($Coverage | Where-Object ReadError)
    if ($Checked.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't evaluate the Azure Policy assignments for any of the $($CouldntRead.Count) account(s) with ACS guardrails ($(@($CouldntRead.ReadError | Select-Object -Unique) -join '; ')). Maester needs Reader on the subscriptions."
        return $null
    }
    if ($CouldntRead.Count -gt 0) {
        $Notes = @($Notes) + "Couldn't evaluate the Azure Policy assignments of $($CouldntRead.Count) account(s): $(@($CouldntRead | ForEach-Object { "$($_.Account) ($($_.ReadError))" }) -join ', ')."
    }

    $Findings = @($Checked | Where-Object { -not $_.Covered })
    if ($Findings.Count -eq 0 -and ($Unread.Count -gt 0 -or $CouldntRead.Count -gt 0)) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@('Partial check: nothing was found in what could be read, but not everything could be read.') + @($Notes)) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result (@("Well done. All $($Checked.Count) account(s) with ACS guardrails are covered by an ACS baseline Azure Policy.") + $Notes -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) account(s) with ACS guardrails and no enforced ACS baseline Azure Policy."
        $Findings | Sort-Object Subscription, Account | ConvertTo-AIGovMarkdownTable -Property 'Subscription', 'Account'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
