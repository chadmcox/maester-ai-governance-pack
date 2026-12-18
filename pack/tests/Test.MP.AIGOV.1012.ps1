function Test-MPAIGOV1012 {
    <#
    .SYNOPSIS
    Finds agent skills with a weak frontmatter description, or exposed to Copilot inside a package
    available or deployed tenant-wide.
    .DESCRIPTION
    Microsoft's Copilot Cowork plugin packaging guide describes an agentSkills manifest section
    (SKILL.md-style packages); this is confirmed live (2026-11-06) as a real elementTypes value (32
    packages in the test tenant). The per-package detail call, GET
    /copilot/admin/catalog/packages/{id}, returns an elementDetails entry with elementType
    'AgentSkills', whose elements[].definition (a JSON string) contains folder,
    expose_skill_to_copilot (boolean), and frontmatter.{name,description} -- all confirmed live
    against a real package ("Moody's Credit MCP"'s "earnings-brief" skill). This test flags a skill
    if either condition holds: its frontmatter.description is empty or shorter than a configurable
    -MinDescriptionLength (default 40 characters) -- Copilot uses this text to decide when to invoke
    the skill, so a missing or vague one risks the skill firing on the wrong request, or never firing
    at all; or expose_skill_to_copilot is true AND the package is available or deployed tenant-wide
    (the same signal MP.AIGOV.1007 and MP.AIGOV.1011 use) -- a skill explicitly exposed to Copilot,
    reachable by everyone by default, should get the same deliberate, scoped rollout review as any
    other tenant-wide tool. The description rule applies only to packages Microsoft didn't publish, because
    only the publisher can rewrite a description; the exposure rule applies to every package. Blocked
    packages and packages allowed for no one are skipped. Microsoft Learn says access to the Package Management API requires a Microsoft Agent 365 license.
    .EXAMPLE
    Test-MPAIGOV1012
    .EXAMPLE
    Test-MPAIGOV1012 -MinDescriptionLength 60
    .LINK
    https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get
    #>
    [MaesterTest(
        Id           = 'MP.AIGOV.1012',
        Title        = 'Agent skill should have a clear description, and should not be exposed to Copilot tenant-wide without review',
        Product      = 'entra',
        Feature      = 'tools',
        Area         = 'ai',
        ResourceType = 'Agent',
        Severity     = 'Medium',
        Control      = 'nist-800-53-r5:CM-7',
        Permission   = 'Graph:Scope:CopilotPackages.Read.All',
        Service      = 'Graph',
        Tag          = 'AIGOV.Lifecycle',
        Lifecycle    = 'Preview',
        LongRunning
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Minimum frontmatter description length (in characters) before a skill is considered to have
        # an adequately descriptive trigger condition. Defaults to 40.
        [MaesterParameter(Setting = 'AIGOV.MinSkillDescriptionLength')]
        [ValidateRange(0, 10000)]
        [int]$MinDescriptionLength = 40
    )

    try {
        Write-Verbose 'Reading the Copilot package catalog for packages with agent skill elements.'
        $Packages = @(
            Get-AIGovCatalogPackage -Select @('id', 'displayName', 'type', 'publisher', 'elementTypes', 'availableTo', 'deployedTo', 'isBlocked')
        )
    } catch {
        $ErrorRecord = $_
    }
    if ($ErrorRecord) {
        if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result (Get-AIGovPackageCatalogSkipMessage)
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
        }
        return $null
    }

    $AllSkillPackages = @($Packages | Where-Object { $_.elementTypes -contains 'AgentSkills' })
    $SkillPackages = @($AllSkillPackages | Where-Object { Test-AIGovPackageUserAccessible -Package $_ })
    $SkippedCount = $AllSkillPackages.Count - $SkillPackages.Count
    $ScopeNote = if ($SkippedCount -gt 0) { " $SkippedCount blocked or allowed-for-no-one package(s) skipped." } else { '' }
    Write-Verbose "Found $($AllSkillPackages.Count) package(s) with an agent skill element; $($SkillPackages.Count) reachable by users."

    $FlaggedSkills = [System.Collections.Generic.List[pscustomobject]]::new()
    $FailedPackageCount = 0
    $MicrosoftWeak = 0
    foreach ($Package in $SkillPackages) {
        $PackageId = [string]$Package.id
        if ([string]::IsNullOrWhiteSpace($PackageId)) { continue }

        $IsTenantWide = ([string]$Package.availableTo -match '(?i)allowedForAll') -or
            ([string]$Package.deployedTo -match '(?i)acquiredForAll')

        try {
            $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "copilot/admin/catalog/packages/$PackageId"
        } catch {
            Write-Verbose "Skipping package $PackageId after a detail-read error: $($_.Exception.Message)"
            $FailedPackageCount++
            continue
        }

        $FromMicrosoft = -not (Test-AIGovCustomPackage -Package $Package)
        $AgentSkillDetails = @($Detail.elementDetails | Where-Object { $_.elementType -eq 'AgentSkills' })
        $PackageHadParseFailure = $false
        $ParsedSkillCount = 0
        foreach ($SkillDetail in $AgentSkillDetails) {
            foreach ($Element in @($SkillDetail.elements)) {
                if ([string]::IsNullOrWhiteSpace($Element.definition)) {
                    $PackageHadParseFailure = $true
                    continue
                }

                try {
                    $Parsed = $Element.definition | ConvertFrom-Json -ErrorAction Stop
                } catch {
                    Write-Verbose "Could not parse an AgentSkills definition for package $PackageId`: $_"
                    $PackageHadParseFailure = $true
                    continue
                }

                $ParsedSkillCount++
                $SkillName = [string]$Parsed.frontmatter.name
                $Description = [string]$Parsed.frontmatter.description
                $ExposeToCopilot = $Parsed.expose_skill_to_copilot -eq $true

                $Weak = $null
                if ($Description.Length -lt $MinDescriptionLength -and $FromMicrosoft) {
                    $MicrosoftWeak++
                } elseif ($Description.Length -lt $MinDescriptionLength) {
                    $Weak = "description is $(if ($Description.Length -eq 0) { 'empty' } else { "only $($Description.Length) character(s)" })"
                }
                $Exposed = $ExposeToCopilot -and $IsTenantWide
                if (-not $Weak -and -not $Exposed) { continue }

                $FlaggedSkills.Add([pscustomobject]@{
                    PackageId   = $PackageId
                    DisplayName = [string]$Package.displayName
                    SkillName   = if ([string]::IsNullOrWhiteSpace($SkillName)) { '(unnamed)' } else { $SkillName }
                    Exposed     = $Exposed
                    Weak        = $Weak
                })
            }
        }
        # A package that lists AgentSkills but yields no readable definition wasn't evaluated.
        if ($PackageHadParseFailure -or $ParsedSkillCount -eq 0) { $FailedPackageCount++ }
    }

    if ($SkillPackages.Count -gt 0 -and $FailedPackageCount -eq $SkillPackages.Count -and $FlaggedSkills.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Error -Result (
            "Could not evaluate any of the $($SkillPackages.Count) package(s) with an agent skill element " +
            "-- every detail call failed or returned no readable definition. See verbose logs for details."
        )
        return $null
    }

    $MicrosoftNote = if ($MicrosoftWeak -gt 0) {
        "`n`n$MicrosoftWeak Microsoft-published skill(s) have a short or empty description. That alone isn't a finding: only the publisher can rewrite it."
    } else { '' }

    if ($FlaggedSkills.Count -eq 0) {
        $Result = "Well done. No agent skill has a weak description or an unreviewed tenant-wide Copilot " +
            "exposure ($($SkillPackages.Count - $FailedPackageCount) package(s) with an agent skill element checked).$ScopeNote"
        if ($FailedPackageCount -gt 0) {
            # A check never passes on data it couldn't read.
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
                "Partial check: nothing was found in what could be read, but $FailedPackageCount package(s) could not be " +
                'evaluated (detail read failed, or a skill definition was missing or unreadable).'
            )
            return $null
        }
        Add-MtTestResultDetail -Result ($Result + $MicrosoftNote)
        return $true
    }

    # One row per package: a package with many skills is one decision about who gets it.
    $ByPackage = @($FlaggedSkills | Group-Object -Property PackageId)
    $Result = "Found $($ByPackage.Count) package(s) with agent skills that have a weak description or an unreviewed " +
        "tenant-wide Copilot exposure ($($FlaggedSkills.Count) skill(s)).$ScopeNote"
    if ($FailedPackageCount -gt 0) {
        $Result += " $FailedPackageCount package(s) could not be evaluated (detail read failed, or a skill definition was missing or unreadable) " +
            'and are not reflected below.'
    }
    $Encode = { param($Text) ConvertTo-AIGovMarkdownCell -Text $Text }
    $Shorten = {
        param([string[]]$Items)
        (@($Items | Select-Object -First 10) -join ', ') + $(if ($Items.Count -gt 10) { ", and $($Items.Count - 10) more" } else { '' })
    }
    $Result += "`n`n| Package ID | Display name | Skills flagged | Reason(s) |"
    $Result += "`n| --- | --- | --- | --- |"
    foreach ($Group in $ByPackage) {
        $Name = [string]$Group.Group[0].DisplayName
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = '(unnamed)' }
        $SkillNames = @($Group.Group | ForEach-Object { & $Encode $_.SkillName })
        $ExposedCount = @($Group.Group | Where-Object Exposed).Count
        $WeakSkills = @($Group.Group | Where-Object Weak | ForEach-Object { "$(& $Encode $_.SkillName): $($_.Weak)" })
        $Reasons = @(
            if ($ExposedCount -gt 0) { "exposed to Copilot in a tenant-wide package ($ExposedCount skill(s))" }
            if ($WeakSkills.Count -gt 0) { & $Shorten $WeakSkills }
        ) -join '; '
        $Result += "`n| $($Group.Name) | $(& $Encode $Name) | $(& $Shorten $SkillNames) | $Reasons |"
    }

    Add-MtTestResultDetail -Result ($Result + $MicrosoftNote) -Severity 'Medium'
    return $false
}
