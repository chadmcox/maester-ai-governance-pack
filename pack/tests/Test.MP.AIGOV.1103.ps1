function Test-MPAIGOV1103 {
    <#
    .SYNOPSIS
    Finds Microsoft Foundry projects whose runtime tool controls don't deny tools by default.
    .DESCRIPTION
    Reads the Microsoft Foundry accounts (kind AIServices) from Azure Resource Graph, then each account's
    projects from Azure Resource Manager (GET {account}/projects, api-version 2026-11-15-preview). Project tool
    controls are stored in the project's properties.toolControls and restrict which tools agents in the project
    can use at run time: defaultAction Deny blocks every tool not listed in allowedTools. Microsoft says that
    when toolControls is absent, it doesn't restrict the project's runtime tool use. toolControls is returned
    only by preview API versions.

    A project fails when:

    - it has no toolControls, so any tool can run;
    - its toolControls.defaultAction isn't Deny; or
    - an allowedTools entry of type mcp has a serverUrl whose host is only a wildcard (such as https://*), which
      lets agents call any MCP server.

    The Azure Policy that limits tools when an agent or toolbox is saved is a separate control, checked by
    MP.AIGOV.1084. No visible AI account at all skips. Visible accounts but no Foundry account, or Foundry
    accounts with no project, is a pass. An account whose projects can't be read is listed; if none can be
    read the test skips, and a clean result with an unread account skips as partial.
    .EXAMPLE
    Test-MPAIGOV1103
    .LINK
    https://learn.microsoft.com/azure/foundry/control-plane/govern-tools
    .LINK
    https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/accounts/projects
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1103',
        Title        = 'Foundry projects should deny tools by default at run time',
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

    # toolControls is in the preview project API (2026-09-15-preview and later); 2026-11-01 doesn't return it.
    $ApiVersion = '2026-11-15-preview'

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

    $Unread = [System.Collections.Generic.List[string]]::new()
    $Projects = @(
        foreach ($Account in $Accounts) {
            try {
                $List = Invoke-AIGovAzureList -RelativeUri "$($Account.id)/projects" -ApiVersion $ApiVersion
            } catch {
                Write-Verbose "Couldn't read the projects of $($Account.id): $($_.Exception.Message)"
                $Unread.Add("$($Account.name) ($($_.Exception.Message))")
                continue
            }
            if ($null -eq $List) {
                $Unread.Add("$($Account.name) (no access)")
                continue
            }
            foreach ($Project in @($List | Where-Object { $null -ne $_ })) {
                [pscustomobject]@{
                    Subscription = [string]$Account.subscriptionId
                    Account      = [string]$Account.name
                    # A child resource name can come back as account/project.
                    Project      = @(([string]$Project.name) -split '/')[-1]
                    ToolControls = $Project.properties.toolControls
                }
            }
        }
    )

    if ($Unread.Count -eq $Accounts.Count) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Couldn't read the projects of any of the $($Accounts.Count) Foundry account(s): $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; '). Maester needs Reader on the subscriptions, and the region must support api-version $ApiVersion."
        )
        return $null
    }

    $Checked = @(
        foreach ($Project in $Projects) {
            $Controls = $Project.ToolControls
            $Default = if ($null -ne $Controls) { [string]$Controls.defaultAction } else { '' }
            $OpenMcp = @(
                if ($null -ne $Controls) {
                    $Controls.allowedTools | Where-Object { $null -ne $_ -and [string]$_.type -eq 'mcp' -and [string]$_.serverUrl } | ForEach-Object {
                        $Url = ([string]$_.serverUrl).Trim()
                        $HostPart = (($Url -replace '^[a-zA-Z][a-zA-Z0-9+.-]*://', '') -split '/', 2)[0]
                        if ($HostPart -eq '*') { $Url }
                    }
                }
            )
            $Reasons = @(
                if ($null -eq $Controls) { 'no tool controls, so any tool can run' }
                elseif ($Default -ne 'Deny') { if ($Default) { "default action is $Default" } else { 'tool controls have no default action' } }
                if ($OpenMcp.Count -gt 0) { "allows every MCP server: $($OpenMcp -join ', ')" }
            )
            $AllowedCount = if ($null -ne $Controls) { @($Controls.allowedTools | Where-Object { $null -ne $_ }).Count } else { 0 }
            $Project | Select-Object Subscription, Account, Project,
                @{ n = 'Default action'; e = { if ($null -eq $Controls) { '(no tool controls)' } elseif ($Default) { $Default } else { '(none)' } } },
                @{ n = 'Allowed tools'; e = { $AllowedCount } },
                @{ n = 'Reason'; e = { $Reasons -join '; ' } }
        }
    )

    $Findings = @($Checked | Where-Object Reason)
    $Notes = @(
        if ($Unread.Count -gt 0) { "Couldn't read the projects of $($Unread.Count) account(s): $(($Unread | ForEach-Object { ConvertTo-AIGovMarkdownCell -Text $_ }) -join '; ')." }
        'toolControls is read from a preview API version and may change. Tool controls restrict tools that Foundry runs for an agent; they don''t govern outbound calls from hosted agent code.'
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
            "No project was found in the $($Accounts.Count) Foundry account(s)."
        } else {
            "Well done. All $($Checked.Count) Foundry project(s) deny tools by default at run time."
        }
        Add-MtTestResultDetail -Result (@($Pass) + $Notes -join "`n`n")
        return $true
    }

    $Result = @(
        "Found $($Findings.Count) of $($Checked.Count) Foundry project(s) whose runtime tool controls don't deny tools by default."
        $Findings | Sort-Object Subscription, Account, Project | ConvertTo-AIGovMarkdownTable -Property 'Account', 'Project', 'Default action', 'Allowed tools', 'Reason'
        $Notes
    ) -join "`n`n"
    Add-MtTestResultDetail -Result $Result -Severity 'Low'
    return $false
}
