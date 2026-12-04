# Dev-only Pester unit tests for Test-MPAIGOV1012. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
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

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1012 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
