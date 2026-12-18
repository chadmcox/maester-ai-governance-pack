function Test-MPAIGOV1043 {
    <#
    .SYNOPSIS
    Checks which Copilot protections your enforced Copilot DLP policies actually turn on.
    .DESCRIPTION
    Reads DLP policies and rules from Security & Compliance PowerShell (Get-MtExo -Request
    DlpCompliancePolicy and DlpComplianceRule). A policy targets Copilot when its Locations include
    the Microsoft 365 Copilot location (470f2276-e011-4e9d-a6ec-20768be3a4b0), its EnforcementPlanes
    include CopilotExperiences, or its legacy Copilot location or workload fields name Copilot, the
    same detection MT.1175 uses. Only policies that are enabled, in Mode 'Enable' and not in
    simulation count, and only their rules that aren't disabled.

    Each enforced rule is classified against the four protections the Copilot location supports:

    - Block prompts with sensitive info types: a sensitive information type condition with
      RestrictAccess UploadText or ExcludeContentProcessing = Block. (Medium if missing)
    - Block labeled files and email: a sensitivity label condition with ExcludeContentProcessing = Block. (Medium if
      missing; needs Microsoft 365 E5-level Purview)
    - Block web search for sensitive prompts: RestrictWebGrounding = true. (Low if missing)
    - Exclude external email from grounding: FromScope NotInOrganization with the processing block.
      (Low if missing; preview)

    A protection counts as on only when a policy that applies to the whole tenant turns it on. A policy
    scoped to users, groups or administrative units, such as a pilot, fails at Low severity and its scope is
    shown; exclusions from a tenant-wide policy are listed and don't fail. The scope is read from the policy's
    Copilot location Inclusions and Exclusions (and PolicyRBACScopes), the same way CIS M365 3.2.3 reads it.
    When the only policies turning a protection on have no readable scope, the test skips.

    MT.1175 and CIS M365 3.2.3 check that an enforced Copilot DLP policy exists; this test checks what
    it protects. When no enforced Copilot DLP policy exists the test skips and leaves that finding to
    MT.1175. Maps to CISA draft SCuBA agent baseline MS.SI.10.2, 10.3, 10.5 and 10.6.
    .EXAMPLE
    Test-MPAIGOV1043
    .LINK
    https://learn.microsoft.com/purview/dlp-microsoft365-copilot-location-learn-about
    .LINK
    https://learn.microsoft.com/powershell/module/exchangepowershell/new-dlpcompliancerule
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1043',
        Title        = 'Copilot DLP policies should block sensitive prompts, labeled content, and web search for sensitive prompts',
        Product      = 'purview',
        Feature      = 'data-loss-prevention',
        Area         = 'data-protection',
        ResourceType = 'Policy',
        Control      = 'nist-800-53-r5:AC-4',
        Permission   = 'SecurityCompliance:Role:View-Only DLP Compliance Management',
        Service      = ('ExchangeOnline', 'SecurityCompliance'),
        Tag          = 'AIGOV.DataProtection',
        Lifecycle    = 'Preview'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose 'Reading DLP policies and rules.'
        $Policies = @(Get-MtExo -Request DlpCompliancePolicy)
        $Rules = @(Get-MtExo -Request DlpComplianceRule)
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|access denied|not authorized') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    $CopilotLocationId = '470f2276-e011-4e9d-a6ec-20768be3a4b0'
    $Enforced = @(
        $Policies | Where-Object {
            $LocationText = (@($_.Locations) | ConvertTo-Json -Depth 10 -Compress) + " $($_.EnforcementPlanes) $($_.Workload) $($_.MicrosoftCopilotLocation)"
            $IsCopilot = $LocationText -match "(?i)$CopilotLocationId|Copilot"
            $IsEnforced = $_.Enabled -ne $false -and -not $_.IsSimulationPolicy -and ([string]::IsNullOrEmpty([string]$_.Mode) -or [string]$_.Mode -eq 'Enable')
            $IsCopilot -and $IsEnforced
        }
    )

    if ($Enforced.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No enforced DLP policy targets the Microsoft 365 Copilot location. MT.1175 reports that finding; create one, then re-run this check.'
        )
        return $null
    }

    # Who each enforced policy applies to: 'Tenant', 'Part' (users, groups or admin units) or 'Unknown'.
    $Scopes = @(
        foreach ($Policy in $Enforced) {
            # Locations is a JSON string; the Copilot entry carries Inclusions and Exclusions.
            $Locations = @($Policy.Locations | Where-Object { $_ } | ForEach-Object {
                    if ($_ -isnot [string]) { $_ } else { try { $_ | ConvertFrom-Json -ErrorAction Stop } catch { $_ } }
                })
            $CopilotEntries = @($Locations | Where-Object { "$($_.Location) $($_.Workload) $($_.Name) $($_.DisplayName) $($_ -as [string])" -match "(?i)$CopilotLocationId|Copilot" })
            $OnlyCopilot = @($Locations | Where-Object { $_ -notin $CopilotEntries }).Count -eq 0

            $Inclusions = @(@($Policy.MicrosoftCopilotLocation | ForEach-Object { if ($_.Inclusions) { $_.Inclusions } else { $_ } }) + @($CopilotEntries.Inclusions) | Where-Object { $_ })
            # The policy-level lists describe the Copilot location only when it's the sole location.
            if ($Inclusions.Count -eq 0 -and $OnlyCopilot) { $Inclusions = @($Policy.LocationInclusions | Where-Object { $_ }) }
            $Exclusions = @($CopilotEntries.Exclusions | Where-Object { $_ })
            if ($Exclusions.Count -eq 0 -and $OnlyCopilot) { $Exclusions = @($Policy.LocationExclusions | Where-Object { $_ }) }

            $Included = @($Inclusions | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.ImmutableIdentity; $_.Identity; $_.Name } } | Where-Object { $_ })
            $Excluded = @($Exclusions | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.DisplayName ?? $_.Name ?? $_.Identity ?? $_.ImmutableIdentity } } | Where-Object { $_ })
            $Units = @($Policy.PolicyRBACScopes | Where-Object { $_ })

            $Reach = if ($Units.Count -gt 0) { 'Part' } elseif ($Included -contains 'All') { 'Tenant' } elseif ($Included.Count -gt 0) { 'Part' } else { 'Unknown' }
            $AppliesTo = if ($Units.Count -gt 0) { "$($Units.Count) administrative unit(s)" }
                elseif ($Reach -eq 'Tenant') { 'Whole tenant' }
                elseif ($Reach -eq 'Part') { (@($Inclusions | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.DisplayName ?? $_.Name ?? $_.Identity ?? $_.ImmutableIdentity } }) | Select-Object -First 10) -join ', ' }
                else { 'Not readable' }

            $Policy | Select-Object @{ n = 'Policy'; e = { [string]$_.Name } }, @{ n = 'Reach'; e = { $Reach } },
                @{ n = 'Applies to'; e = { $AppliesTo } }, @{ n = 'Excludes'; e = { ($Excluded | Select-Object -First 10) -join ', ' } }
        }
    )

    $PolicyNames = @($Enforced | ForEach-Object { [string]$_.Name })
    $ActiveRules = @($Rules | Where-Object { [string]$_.ParentPolicyName -in $PolicyNames -and $_.Disabled -ne $true })

    # Rules made in PowerShell name the Copilot activity in RestrictAccess (setting = UploadText or
    # ExcludeContentProcessing). Rules made in the Purview portal can leave setting empty and put the
    # activity in AdvancedRule as HasActivity = UploadText (seen live, Nov 18 2026).
    $Classified = @(
        $ActiveRules | Select-Object @{ n = 'Rule'; e = { [string]$_.Name } }, @{ n = 'Policy'; e = { [string]$_.ParentPolicyName } },
            @{ n = 'Conditions'; e = { (@($_.ContentContainsSensitiveInformation) | ConvertTo-Json -Depth 20 -Compress) + " $($_.AdvancedRule)" } },
            @{ n = 'PromptActivity'; e = { "$($_.HasActivity) $($_.AdvancedRule)" -match '(?i)UploadText' } },
            @{ n = 'Block'; e = { @($_.RestrictAccess | Where-Object { [string]$_.value -eq 'Block' } | ForEach-Object { [string]$_.setting }) } },
            @{ n = 'WebSearch'; e = { $_.RestrictWebGrounding -eq $true } },
            @{ n = 'External'; e = { [string]$_.FromScope -match '(?i)NotInOrganization' } } |
            Select-Object Rule, Policy, Conditions, WebSearch, External,
                @{ n = 'Blocks'; e = { $_.Block -contains 'ExcludeContentProcessing' -or (@($_.Block | Where-Object { -not $_ }).Count -gt 0 -and -not $_.PromptActivity) } },
                @{ n = 'BlocksPrompts'; e = { @($_.Block | Where-Object { $_ -in 'UploadText', 'ExcludeContentProcessing' }).Count -gt 0 -or (@($_.Block | Where-Object { -not $_ }).Count -gt 0 -and $_.PromptActivity) } } |
            Select-Object Rule, Policy, WebSearch, External, Blocks, BlocksPrompts,
                @{ n = 'HasLabels'; e = { $_.Conditions -match '(?i)"type"\s*:\s*"Sensitivity"|"labels"\s*:\s*\[\s*\{' } },
                @{ n = 'HasSits'; e = { $_.Conditions -match '(?i)"sensitivetypes"\s*:\s*\[\s*\{' -or ($_.Conditions -match '(?i)"name"\s*:' -and $_.Conditions -notmatch '(?i)"labels"\s*:\s*\[\s*\{') } }
    )

    # One row per protection the Copilot location supports: name, weight if missing, and the rule test.
    $Checks = @(
        , @('Block prompts with sensitive info types', 'Medium', { $_.BlocksPrompts -and $_.HasSits -and -not $_.External })
        , @('Block labeled files and email', 'Medium', { $_.Blocks -and $_.HasLabels })
        , @('Block web search for sensitive prompts', 'Low', { $_.WebSearch })
        , @('Exclude external email from grounding', 'Low', { $_.External -and $_.Blocks })
    )
    $Protections = @(
        $Checks | ForEach-Object {
            $Check = $_
            $Names = @($Classified | Where-Object $Check[2] | ForEach-Object { $_.Policy })
            $Reaches = @($Scopes | Where-Object { $_.Policy -in $Names } | ForEach-Object { $_.Reach })
            $Status = if ($Names.Count -eq 0) { 'Missing' }
                elseif ($Reaches -contains 'Tenant') { 'On' }
                elseif ($Reaches -contains 'Unknown') { 'Scope not readable' }
                else { 'Only part of the tenant' }
            $Check[0] | Select-Object @{ n = 'Protection'; e = { $_ } }, @{ n = 'Weight'; e = { $Check[1] } }, @{ n = 'Status'; e = { $Status } }
        }
    )

    $Table = $Protections | ConvertTo-AIGovMarkdownTable -Property 'Protection', 'Status'
    $ScopeTable = $Scopes | Sort-Object Policy | ConvertTo-AIGovMarkdownTable -Property 'Policy', 'Applies to', 'Excludes'
    $Missing = @($Protections | Where-Object Status -EQ 'Missing')
    $Partial = @($Protections | Where-Object Status -EQ 'Only part of the tenant')
    $Unknown = @($Protections | Where-Object Status -EQ 'Scope not readable')

    if ($Missing.Count -eq 0 -and $Partial.Count -eq 0 -and $Unknown.Count -gt 0) {
        # A check never passes on data it couldn't read.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            "Partial check: couldn't read who the Copilot DLP policies apply to, so $($Unknown.Count) protection(s) can't be confirmed for the whole tenant. Check the location scope of these policies in the Purview portal: $(@($Scopes | Where-Object Reach -EQ 'Unknown' | ForEach-Object { $_.Policy }) -join ', ')."
        )
        return $null
    }

    if ($Missing.Count -eq 0 -and $Partial.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. All four Copilot protections are on in enforced DLP policies that apply to the whole tenant.`n`n$Table`n`n$ScopeTable"
        return $true
    }

    $Severity = if (@($Missing | Where-Object { $_.Weight -eq 'Medium' }).Count -gt 0) { 'Medium' } else { 'Low' }
    $Summary = @(
        if ($Missing.Count -gt 0) { "leave $($Missing.Count) of 4 Copilot protections off" }
        if ($Partial.Count -gt 0) { "turn $($Partial.Count) of 4 protections on for only part of the tenant" }
    ) -join ' and '
    Add-MtTestResultDetail -Severity $Severity -Result (
        "$($Enforced.Count) enforced Copilot DLP polic(ies) with $($ActiveRules.Count) active rule(s) $Summary." +
        "`n`n$Table`n`n$ScopeTable`n`nRule conditions are matched from the rule's text; confirm a 'Missing' row in the Purview portal before changing a policy."
    )
    return $false
}
