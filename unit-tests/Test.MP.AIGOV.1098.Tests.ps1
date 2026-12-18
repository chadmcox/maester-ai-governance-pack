BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1098.ps1"

    $script:Uri = '^identityGovernance/lifecycleWorkflows/lifecyclePolicies$'

    function New-LifecyclePolicy {
        param(
            [string]$Name, [bool]$Enabled = $true, [string]$Source = 'userCreated', [string]$ScopeType,
            [object[]]$RuleStates = @($true), [switch]$NoRules, [string]$Type = 'agentIdentityLifecyclePolicy'
        )
        $Policy = [ordered]@{
            '@odata.type'     = "#microsoft.graph.identityGovernance.$Type"
            id                = "id-$Name"
            displayName       = $Name
            policySource      = $Source
            isEnabled         = $Enabled
            scope             = if ($ScopeType) { [pscustomobject]@{ '@odata.type' = "#microsoft.graph.identityGovernance.$ScopeType"; includedAgentBuilderPlatforms = 'foundry' } } else { $null }
            enforcementAction = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.identityGovernance.disableThenDeleteEnforcementAction' }
        }
        if (-not $NoRules) {
            $Policy.rules = @($RuleStates | ForEach-Object { [pscustomobject]@{ '@odata.type' = '#microsoft.graph.identityGovernance.inactivityRule'; isEnabled = $_ } })
        }
        [pscustomobject]$Policy
    }
}

Describe 'Test-MPAIGOV1098' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'reads the v1.0 list without $select and passes for an enabled policy over all agent identities' {
        Set-AIGovGraphRoute @(, @($script:Uri, @(
                    (New-LifecyclePolicy 'Agent reconfirmation')
                    (New-LifecyclePolicy 'Guests' -Type 'guestLifecyclePolicy' -Enabled $false)
                )))
        Test-MPAIGOV1098 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $ApiVersion -eq 'v1.0' -and $null -eq $Select }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $null -eq $Severity -and $Result -match 'Well done. 1 enabled' -and $Result -match 'Agent reconfirmation \| userCreated \| Yes \| All agent identities \| 1 \| disableThenDelete' -and $Result -notmatch 'Guests'
        }
    }

    It 'reads a policy on its own when the list leaves out its rules and source (live run, Dec 18, 2026)' {
        Set-AIGovGraphRoute @(
            , @($script:Uri, @((New-LifecyclePolicy 'Default' -Source '' -NoRules)))
            , @('^identityGovernance/lifecycleWorkflows/lifecyclePolicies/id-Default$', (New-LifecyclePolicy 'Default' -Source 'systemDefault'))
        )
        Test-MPAIGOV1098 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { [string]$RelativeUri[0] -ceq 'identityGovernance/lifecycleWorkflows/lifecyclePolicies/id-Default' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. ' -and $Result -cmatch 'Default \| systemDefault \| Yes \| All agent identities \| 1 \|' }
    }

    It 'keeps the listed policy and skips as partial when reading it on its own fails' {
        Set-AIGovGraphRoute @(
            , @($script:Uri, @((New-LifecyclePolicy 'Custom' -NoRules)))
            , @('^identityGovernance/lifecycleWorkflows/lifecyclePolicies/id-Custom$', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1098 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' }
    }

    It 'passes for the enabled default policy with exclusions when it returns no rules' {
        Set-AIGovGraphRoute @(, @($script:Uri, @((New-LifecyclePolicy 'Default' -Source 'systemDefault' -ScopeType 'allExcludingSpecificObjectsSubjectSet' -NoRules))))
        Test-MPAIGOV1098 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'All except selected agent identities' -and $Result -match 'built in' }
    }

    It 'fails High when only guest lifecycle policies exist' {
        Set-AIGovGraphRoute @(, @($script:Uri, @((New-LifecyclePolicy 'Guests' -Type 'guestLifecyclePolicy'))))
        Test-MPAIGOV1098 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'No agent identity lifecycle policy was found \(1 lifecycle' }
    }

    It 'fails High when no agent identity lifecycle policy is enabled' {
        Set-AIGovGraphRoute @(, @($script:Uri, @((New-LifecyclePolicy 'Default' -Source 'systemDefault' -Enabled $false -NoRules), (New-LifecyclePolicy 'Custom' -Enabled $false))))
        Test-MPAIGOV1098 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'None of the 2' -and $Result -match '\| Default \| systemDefault \| No \|' }
    }

    It 'fails Medium when enabled policies cover only selected agents or have no enabled rule' {
        Set-AIGovGraphRoute @(, @($script:Uri, @(
                    (New-LifecyclePolicy 'Pilot' -ScopeType 'selectedObjectsSubjectSet')
                    (New-LifecyclePolicy 'Foundry only' -ScopeType 'selectedAgentBuilderPlatformsSubjectSet')
                    (New-LifecyclePolicy 'Rules off' -RuleStates @($false, $false))
                )))
        Test-MPAIGOV1098 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 3 enabled' -and $Result -match 'Selected agent identities only' -and
            $Result -match 'Only agents built in: foundry' -and $Result -match 'Rules off \| userCreated \| Yes \| All agent identities \| 0 \|'
        }
    }

    It 'skips as a partial check when an enabled policy over all agent identities returns no rules' {
        Set-AIGovGraphRoute @(, @($script:Uri, @((New-LifecyclePolicy 'Custom' -NoRules), (New-LifecyclePolicy 'Pilot' -ScopeType 'selectedObjectsSubjectSet'))))
        Test-MPAIGOV1098 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match 'Custom\.$' }
    }

    It 'skips as a partial check when an enabled policy has an undocumented scope type' {
        Set-AIGovGraphRoute @(, @($script:Uri, @((New-LifecyclePolicy 'New scope' -ScopeType 'someFutureSubjectSet'))))
        Test-MPAIGOV1098 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'New scope' }
    }

    It 'skips as a partial check when no policy returns its type' {
        $Untyped = New-LifecyclePolicy 'No type'
        $Untyped.'@odata.type' = $null
        Set-AIGovGraphRoute @(, @($script:Uri, @($Untyped)))
        Test-MPAIGOV1098 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'returned no @odata.type' }
    }

    It 'skips as not authorized on a 403' {
        Set-AIGovGraphRoute @(, @($script:Uri, 'throw:403 Forbidden'))
        Test-MPAIGOV1098 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips with an error on any other failure' {
        Set-AIGovGraphRoute @(, @($script:Uri, 'throw:404 Not Found'))
        Test-MPAIGOV1098 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}
