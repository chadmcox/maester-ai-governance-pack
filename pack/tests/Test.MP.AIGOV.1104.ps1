function Test-MPAIGOV1104 {
    <#
    .SYNOPSIS
    Finds Foundry accounts with no Azure Policy that allows only approved container images for hosted agents.
    .DESCRIPTION
    Reads the Microsoft Foundry accounts (kind AIServices) from Azure Resource Graph, then each
    subscription's Azure Policy assignments, including ones inherited from management groups. An account
    passes when an enforced assignment of the preview built-in policy "[Preview]: Microsoft Foundry hosted
    agents should only use allowed container images" (d0d9ac6c-628b-46c1-a177-eb22b12ce588) applies to it, at
    management group, subscription, resource group or account scope, directly or in an initiative.

    A hosted agent deployed from a container runs whatever image its definition names. Without this policy,
    anyone who can deploy a hosted agent can run any image from any registry they can reach. An empty
    allowedContainerImages list matches no image, so with Deny it rejects every container-based hosted agent:
    that still counts, and suits a tenant that doesn't use them. The deny-list built-in ("...should not use
    denied container images", 215c2c77-3afb-4f55-be2f-709b60dc8d53) doesn't count, because it lets every
    image it doesn't list through.

    An assignment doesn't count when it is DoNotEnforce, has its effect set to Disabled, lists the account or a
    parent of it in notScopes, or applies only to something inside the account. Audit counts: it reports
    images that a Deny would reject. Policy exemptions aren't read, and the approved images themselves aren't
    judged. Hosted agents can't be read from Azure Resource Manager, so the test can't tell which accounts use
    them.

    No visible AI account at all skips. Visible accounts but no Foundry account is a pass. Skips when no
    subscription's assignments can be read.
    .EXAMPLE
    Test-MPAIGOV1104
    .LINK
    https://learn.microsoft.com/azure/foundry/how-to/agent-deployment-policy
    .LINK
    https://learn.microsoft.com/azure/ai-services/policy-reference
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1104',
        Title        = 'Foundry accounts should allow only approved container images for hosted agents with Azure Policy',
        Product      = 'azure',
        Feature      = 'agents',
        Area         = 'ai',
        ResourceType = 'AzureResource',
        Severity     = 'Low',
        Control      = 'nist-800-53-r5:CM-7(5)',
        Permission   = 'Azure:Role:Reader',
        Service      = 'Azure',
        Tag          = 'AIGOV.AccessControl',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Built-in, preview: Microsoft Foundry hosted agents should only use allowed container images.
    $DefinitionId = 'd0d9ac6c-628b-46c1-a177-eb22b12ce588'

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

    $Coverage = @(Get-AIGovPolicyCoverage -DefinitionId $DefinitionId -Account $Accounts)
    $Checked = @($Coverage | Where-Object { -not $_.ReadError })
    $CouldntRead = @($Coverage | Where-Object ReadError)
    if ($Checked.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Couldn't evaluate the Azure Policy assignments for any of the $($CouldntRead.Count) Foundry account(s) ($(@($CouldntRead.ReadError | Select-Object -Unique) -join '; ')). Maester needs Reader on the subscriptions."
        return $null
    }

    $Notes = @(
        if ($CouldntRead.Count -gt 0) { "Couldn't evaluate the Azure Policy assignments of $($CouldntRead.Count) account(s): $(@($CouldntRead | ForEach-Object { "$($_.Account) ($($_.ReadError))" }) -join ', ')." }
        'This policy definition is in preview and is rolling out by region. The test doesn''t check which images are approved, or Azure Policy exemptions. If you don''t use container-based hosted agents, assign the policy with an empty list: it then rejects every container image.'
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
        Add-MtTestResultDetail -Result (@("Well done. All $($Checked.Count) Foundry account(s) are covered by an Azure Policy that allows only approved container images for hosted agents.") + $Notes -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) Foundry account(s) with no enforced Azure Policy that allows only approved container images for hosted agents."
        $Findings | Sort-Object Subscription, Account | ConvertTo-AIGovMarkdownTable -Property 'Subscription', 'Account'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
