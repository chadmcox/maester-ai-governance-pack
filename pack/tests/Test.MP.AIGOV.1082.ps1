function Test-MPAIGOV1082 {
    <#
    .SYNOPSIS
    Finds Microsoft Foundry guardrails in ACS format that don't check tool calls and tool results.
    .DESCRIPTION
    Reads the accounts from Azure Resource Graph, then each account's RAI policies (GET
    {account}/raiPolicies, api-version 2026-11-15-preview) from Azure Resource Manager. A guardrail in
    Agent Control Specification (ACS) format has properties.format = ACS and a manifest in
    properties.acs. The manifest binds a policy to each intervention point it checks. An ACS guardrail
    fails when its manifest has no binding for:

    - pre_tool_call: the arguments an agent sends to a tool aren't checked.
    - post_tool_call: what a tool returns to the agent isn't checked.

    A prompt injection that arrives in a tool result, or a tool call an agent was steered into, is only
    stopped if one of these two points is bound. A guardrail with no format, or format ContentFilters, is
    the older content-filter style and is counted for information. This test checks that the binding
    exists. It can't judge what the Rego policy behind it allows.

    api-version 2026-11-15-preview is the version that returns the ACS properties. Microsoft says the
    stable 2026-11-01 version doesn't, so a region or cloud without the preview version can't be read and
    the test skips. No visible account skips; no ACS guardrail is a pass.
    .EXAMPLE
    Test-MPAIGOV1082
    .LINK
    https://learn.microsoft.com/azure/foundry/guardrails/intervention-points
    .LINK
    https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2026-11-15-preview/accounts/raipolicies
    .LINK
    https://learn.microsoft.com/security/benchmark/azure/mcsb-v2-artificial-intelligence-security
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1082',
        Title        = 'Foundry ACS guardrails should check tool calls and tool results',
        Product      = 'azure',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'AzureResource',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:SI-10',
        Permission   = 'Azure:Role:Reader',
        Service      = 'Azure',
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # properties.format and properties.acs are returned by this preview version, not by 2026-11-01.
    $ApiVersion = '2026-11-15-preview'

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

    $AllPolicies = @(foreach ($Row in $Read) { $Row.Policies | Where-Object { $null -ne $_ } | Select-Object @{ n = 'Account'; e = { $Row.Account } }, @{ n = 'Subscription'; e = { $Row.Subscription } }, name, properties })
    $AcsPolicies = @($AllPolicies | Where-Object { [string]$_.properties.format -eq 'ACS' })

    $Checked = @(
        foreach ($Policy in $AcsPolicies) {
            $Points = $Policy.properties.acs.intervention_points
            $Reasons = @(
                if ($null -eq $Points) { 'the manifest wasn''t returned, so tool checks can''t be confirmed' } else {
                    if ($null -eq $Points.pre_tool_call) { 'no pre_tool_call binding: tool call arguments aren''t checked' }
                    if ($null -eq $Points.post_tool_call) { 'no post_tool_call binding: tool results aren''t checked' }
                }
            )
            $Policy | Select-Object Account, Subscription, @{ n = 'RAI policy'; e = { $_.name } },
                @{ n = 'Status'; e = { if ($Reasons.Count -gt 0) { 'Fail' } else { 'Pass' } } },
                @{ n = 'Reason'; e = { $Reasons -join '; ' } }
        }
    )

    $Findings = @($Checked | Where-Object Status -EQ 'Fail')
    $Notes = @(
        if ($AllPolicies.Count -gt $AcsPolicies.Count) { "$($AllPolicies.Count - $AcsPolicies.Count) RAI policy or policies are content-filter guardrails, not ACS format, and aren't judged here." }
        if ($Unread.Count -gt 0) { "Couldn't read the RAI policies of $($Unread.Count) account(s): $(@($Unread.Account) -join ', ')." }
        'This test checks that a tool call and tool result binding exists. It can''t judge what the Rego policy behind a binding allows, or whether a hosted agent actually uses the guardrail.'
    )

    if ($Findings.Count -eq 0 -and $Unread.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            (@('Partial check: nothing was found in what could be read, but not everything could be read.') + @($Notes)) -join ' '
        )
        return $null
    }

    if ($Findings.Count -eq 0) {
        $Pass = if ($Checked.Count -eq 0) {
            "No RAI policy in $($Read.Count) AI account(s) is in ACS format."
        } else {
            "Well done. All $($Checked.Count) ACS guardrail(s) bind both pre_tool_call and post_tool_call."
        }
        Add-MtTestResultDetail -Result (@($Pass) + $Notes -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) ACS guardrail(s) that don't check tool calls, tool results, or both."
        $Findings | Sort-Object Subscription, Account, 'RAI policy' | ConvertTo-AIGovMarkdownTable -Property 'Account', 'RAI policy', 'Reason'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Medium'
    return $false
}
