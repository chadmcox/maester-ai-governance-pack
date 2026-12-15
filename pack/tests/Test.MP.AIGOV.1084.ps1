function Test-MPAIGOV1084 {
    <#
    .SYNOPSIS
    Finds subscriptions with Foundry accounts that have no Azure Policy limiting agent kinds or agent tools.
    .DESCRIPTION
    Reads the Microsoft Foundry accounts (kind AIServices) from Azure Resource Graph, then each
    subscription's Azure Policy assignments, including ones inherited from management groups. A
    subscription passes when it has an enforced assignment of at least one of these preview built-in
    policies, which limit what a Foundry agent can be or use:

    - [Preview]: Microsoft Foundry agents should only use allowed agent kinds
      (85455646-5d02-433e-a42d-265151140427)
    - [Preview]: Microsoft Foundry agents should not use denied agent kinds
      (b6ca2367-8597-4a3f-ab19-48f58d6d9278)
    - [Preview]: Microsoft Foundry agents and toolboxes should only use approved tools
      (e7352ad2-6c86-4a07-9573-47f67b557ba8)

    Without one, any developer with access to a Foundry project can create an agent of any kind, such as a
    hosted container agent, or attach any tool or MCP server. An assignment doesn't count when it is
    DoNotEnforce, has its effect set to Disabled, lists the subscription in notScopes, or applies only to
    a resource group. Audit counts: it reports what a restriction would deny. This test doesn't read the
    allowed or denied values, so a policy with an empty list still passes. Policy exemptions aren't read.

    No Foundry accounts is a pass. Skips when no subscription's assignments can be read.
    .EXAMPLE
    Test-MPAIGOV1084
    .LINK
    https://learn.microsoft.com/azure/foundry/how-to/agent-deployment-policy
    .LINK
    https://learn.microsoft.com/azure/foundry/control-plane/govern-tools
    .LINK
    https://learn.microsoft.com/security/benchmark/azure/mcsb-v2-artificial-intelligence-security
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1084',
        Title        = 'Subscriptions with Foundry accounts should assign an Azure Policy that limits agent kinds or tools',
        Product      = 'azure',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'AzureResource',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:CM-7',
        Service      = 'Azure',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Built-in definitions, all preview: allowed agent kinds, denied agent kinds, approved tools.
    $DefinitionIds = @('85455646-5d02-433e-a42d-265151140427', 'b6ca2367-8597-4a3f-ab19-48f58d6d9278', 'e7352ad2-6c86-4a07-9573-47f67b557ba8')

    try {
        $Accounts = @(Get-AIGovAzureAiAccount | Where-Object { [string]$_.kind -eq 'AIServices' })
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for AI accounts." -SkippedError $_
        return $null
    }
    if ($Accounts.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No Microsoft Foundry (Azure AI Services) accounts were found in the subscriptions Maester can read.'
        return $true
    }

    $Coverage = @(Get-AIGovPolicyCoverage -DefinitionId $DefinitionIds -Account $Accounts)
    $Checked = @($Coverage | Where-Object { -not $_.ReadError })
    $CouldntRead = @($Coverage | Where-Object ReadError)
    if ($Checked.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't evaluate the Azure Policy assignments of any of the $($CouldntRead.Count) subscription(s) ($(@($CouldntRead.ReadError | Select-Object -Unique) -join '; ')) with Foundry accounts. Maester needs Reader on them."
        return $null
    }

    $Notes = @(
        if ($CouldntRead.Count -gt 0) { "Couldn't evaluate the Azure Policy assignments of $($CouldntRead.Count) subscription(s): $(@($CouldntRead | ForEach-Object { "$($_.Subscription) ($($_.ReadError))" }) -join ', ')." }
        'These policy definitions are in preview and may not be offered in every region or cloud. The test doesn''t read the allowed or denied values, or Azure Policy exemptions.'
    )

    $Findings = @($Checked | Where-Object { -not $_.Covered })
    if ($Findings.Count -eq 0 -and $CouldntRead.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@('Partial check: nothing was found in what could be read, but not everything could be read.') + @($Notes)) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result (@("Well done. All $($Checked.Count) subscription(s) with Foundry accounts have an Azure Policy that limits agent kinds or tools.") + $Notes -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) subscription(s) with Foundry accounts and no enforced Azure Policy that limits agent kinds or tools."
        $Findings | Sort-Object Subscription | Select-Object Subscription, @{ n = 'Foundry accounts'; e = { $_.Accounts -join ', ' } } |
            ConvertTo-AIGovMarkdownTable -Property 'Subscription', 'Foundry accounts'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
