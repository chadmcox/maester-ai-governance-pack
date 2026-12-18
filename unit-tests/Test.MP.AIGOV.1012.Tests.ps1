# Dev-only Pester unit tests for Test-MPAIGOV1012. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1012.ps1"

    function Set-SkillRoute([string]$Type, [string]$Description, [bool]$Expose = $false) {
        $Definition = @{ expose_skill_to_copilot = $Expose; frontmatter = @{ name = 'summarize'; description = $Description } } | ConvertTo-Json -Depth 5
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Skills'; type = $Type; elementTypes = @('AgentSkills'); availableTo = 'allowedForAll'; deployedTo = 'acquiredForNone' }))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentSkills'; elements = @([pscustomobject]@{ definition = $Definition }) }) })
        )
    }
    $script:Clear = 'Use when the user asks for a summary of a quarterly earnings report.'
}

Describe 'Test-MPAIGOV1012' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes for a clear description that is not exposed to Copilot' {
        Set-SkillRoute -Type 'lob' -Description $Clear
        Test-MPAIGOV1012 | Should -BeTrue
    }

    It 'fails on a short description in a package Microsoft did not publish' {
        Set-SkillRoute -Type 'lob' -Description 'Summarize'
        Test-MPAIGOV1012 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'description is only 9' }
    }

    It 'does not fail on a short description in a Microsoft-published package, and says how many' {
        Set-SkillRoute -Type 'firstParty' -Description 'Summarize'
        Test-MPAIGOV1012 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '1 Microsoft-published skill\(s\)' }
    }

    It 'still fails on tenant-wide exposure in a Microsoft-published package' {
        Set-SkillRoute -Type 'firstParty' -Description 'Summarize' -Expose $true
        Test-MPAIGOV1012 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'exposed to Copilot' -and $Result -notmatch 'description is only' }
    }

    It 'skips a <Name> package offered to everyone (issue #94)' -ForEach @(
        @{ Name = 'blocked'; Blocked = $true; Available = 'allowedForAll' }
        @{ Name = 'allowed-for-no-one'; Blocked = $false; Available = 'allowedForNone' }
    ) {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; type = 'lob'; elementTypes = @('AgentSkills'); isBlocked = $Blocked; availableTo = $Available; deployedTo = 'acquiredForAll' }))
        )
        Test-MPAIGOV1012 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '1 blocked or allowed-for-no-one package\(s\) skipped' }
    }

    It 'reports one row per package, however many skills it has' {
        $Elements = @(1..12 | ForEach-Object {
                $Description = if ($_ -eq 1) { 'Short' } else { $Clear }
                [pscustomobject]@{ definition = (@{ expose_skill_to_copilot = $true; frontmatter = @{ name = "skill$_"; description = $Description } } | ConvertTo-Json -Depth 5) }
            })
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Many | skills'; type = 'lob'; elementTypes = @('AgentSkills'); availableTo = 'allowedForAll'; deployedTo = 'acquiredForNone' }))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentSkills'; elements = $Elements }) })
        )
        Test-MPAIGOV1012 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match '^Found 1 package\(s\).*\(12 skill\(s\)\)' -and
            @($Result -split "`n" | Where-Object { $_ -match '^\| p1 \|' }).Count -eq 1 -and
            $Result -match 'Many &#124; skills' -and $Result -match 'and 2 more' -and
            $Result -match 'tenant-wide package \(12 skill\(s\)\); skill1: description is only 5'
        }
    }

    It 'skips when <Name> (issue #127)' -ForEach @(
        @{ Name = 'the detail has no AgentSkills element'; Detail = @{ elementDetails = @() } }
        @{ Name = 'the skill definition is empty'; Detail = @{ elementDetails = @(@{ elementType = 'AgentSkills'; elements = @(@{ definition = '' }) }) } }
    ) {
        $script:Detail = [pscustomobject]$Detail
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @([pscustomobject]@{ id = 'p1'; displayName = 'Skills'; type = 'lob'; elementTypes = @('AgentSkills') }))
            , @('^copilot/admin/catalog/packages/p1$', $script:Detail)
        )
        Test-MPAIGOV1012 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -cmatch '^Could not evaluate any of the 1 package\(s\) with an agent skill element'
        }
    }

    It 'skips as partial when one package is clean and another cannot be read' {
        $Definition = @{ expose_skill_to_copilot = $false; frontmatter = @{ name = 'summarize'; description = $Clear } } | ConvertTo-Json -Depth 5
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @(
                    [pscustomobject]@{ id = 'p1'; displayName = 'Skills'; type = 'lob'; elementTypes = @('AgentSkills'); availableTo = 'allowedForAll' }
                    [pscustomobject]@{ id = 'p2'; displayName = 'Other'; type = 'lob'; elementTypes = @('AgentSkills'); availableTo = 'allowedForAll' }
                ))
            , @('^copilot/admin/catalog/packages/p1$', [pscustomobject]@{ elementDetails = @([pscustomobject]@{ elementType = 'AgentSkills'; elements = @([pscustomobject]@{ definition = $Definition }) }) })
            , @('^copilot/admin/catalog/packages/p2$', 'throw:503 Service Unavailable')
        )
        Test-MPAIGOV1012 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: nothing was found in what could be read, but 1 package\(s\) could not be evaluated'
        }
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1012 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
