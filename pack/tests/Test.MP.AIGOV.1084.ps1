function Test-MPAIGOV1084 {
    <#
    .SYNOPSIS
    Finds subscriptions with Foundry accounts that have no Azure Policy limiting agent kinds or agent tools.
    .DESCRIPTION
    Reads the Microsoft Foundry accounts (kind AIServices) from Azure Resource Graph, then each
    subscription's Azure Policy assignments, including ones inherited from management groups. An
    account passes when an enforced assignment of at least one of these preview built-in policies applies
    to it, at management group, subscription, resource group or account scope. They limit what a Foundry
    agent can be or use:

    - [Preview]: Microsoft Foundry agents should only use allowed agent kinds
      (85455646-5d02-433e-a42d-265151140427)
    - [Preview]: Microsoft Foundry agents should not use denied agent kinds
      (b6ca2367-8597-4a3f-ab19-48f58d6d9278)
    - [Preview]: Microsoft Foundry agents and toolboxes should only use approved tools
      (e7352ad2-6c86-4a07-9573-47f67b557ba8)

    Without one, any developer with access to a Foundry project can create an agent of any kind, such as a
    hosted container agent, or attach any tool or MCP server. An assignment doesn't count when it is
    DoNotEnforce, has its effect set to Disabled, lists the account or a parent of it in notScopes, or
    applies only to something inside the account. A denied agent kinds assignment with an empty
    deniedAgentKinds list restricts nothing and doesn't count. Audit counts: it reports what a restriction
    would deny. The other values aren't read. Policy exemptions aren't read.

    No visible AI account at all skips. Visible accounts but no Foundry account is a pass. Skips when no subscription's assignments can be read.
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
        Permission   = 'Azure:Role:Reader',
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
        $AllAccounts = @(Get-AIGovAzureAiAccount)
    } catch {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't query Azure Resource Graph for AI accounts." -SkippedError $_
        return $null
    }
    if ($AllAccounts.Count -eq 0) {
        # Resource Graph returns nothing, not an error, without Reader.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No Azure OpenAI or Azure AI Services account is visible to Maester, so nothing was checked. An identity without Reader on the subscriptions sees none.'
        return $null
    }
    $Accounts = @($AllAccounts | Where-Object { [string]$_.kind -eq 'AIServices' })
    if ($Accounts.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No Microsoft Foundry (Azure AI Services) accounts were found in the subscriptions Maester can read.'
        return $true
    }

    $DenyList = @{ 'b6ca2367-8597-4a3f-ab19-48f58d6d9278' = 'deniedAgentKinds' }
    $Coverage = @(Get-AIGovPolicyCoverage -DefinitionId $DefinitionIds -Account $Accounts -DenyListParameter $DenyList)
    $Checked = @($Coverage | Where-Object { -not $_.ReadError })
    $CouldntRead = @($Coverage | Where-Object ReadError)
    if ($Checked.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't evaluate the Azure Policy assignments for any of the $($CouldntRead.Count) Foundry account(s) ($(@($CouldntRead.ReadError | Select-Object -Unique) -join '; ')). Maester needs Reader on the subscriptions."
        return $null
    }

    $Notes = @(
        if ($CouldntRead.Count -gt 0) { "Couldn't evaluate the Azure Policy assignments of $($CouldntRead.Count) account(s): $(@($CouldntRead | ForEach-Object { "$($_.Account) ($($_.ReadError))" }) -join ', ')." }
        'These policy definitions are in preview and may not be offered in every region or cloud. The test doesn''t check which values are allowed or denied, or Azure Policy exemptions.'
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
        Add-MtTestResultDetail -Result (@("Well done. All $($Checked.Count) Foundry account(s) are covered by an Azure Policy that limits agent kinds or tools.") + $Notes -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) Foundry account(s) with no enforced Azure Policy that limits agent kinds or tools."
        $Findings | Sort-Object Subscription, Account | ConvertTo-AIGovMarkdownTable -Property 'Subscription', 'Account'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
