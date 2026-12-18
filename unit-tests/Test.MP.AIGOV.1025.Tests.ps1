# Dev-only Pester unit tests for Test-MPAIGOV1025. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCostManagementSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingLimit.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1025.ps1"
}

Describe 'Test-MPAIGOV1025' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes for an enabled, group-scoped, fully configured policy' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Pilot' -PerUser 5000))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1'; displayName = 'Pilot users' }))
            , @('^groups/g1$', [pscustomobject]@{ id = 'g1' })
        )
        Test-MPAIGOV1025 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Well done' -and
            $Result -ceq 'Well done. All 1 spending policy(ies) are enabled and fully configured, and group-scoped ones point at existing groups.'
        }
    }

    It 'judges a policy of an undocumented type only on status, without group, per-user or billing-method rules' {
        $Other = New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other' -PerUser 500 -Billing @('notSpecified')
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-AIGovPolicy -Id 'p1' -Name 'Pilot' -PerUser 5000), $Other))
            , @('spendingPolicies/p1/.*assignedGroups$', @([pscustomobject]@{ id = 'g1'; displayName = 'Pilot users' }))
            , @('^groups/g1$', [pscustomobject]@{ id = 'g1' })
        )
        Test-MPAIGOV1025 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'spendingPolicies/r1/' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -cmatch '^Well done\. All 1 spending policy\(ies\)' -and $Result -match 'judged on status only' -and $Result -match 'Studio envs \(not judged: policy type undocumentedSpendingPolicy'
        }
    }

    It 'fails a policy of an undocumented type that is disabled' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other' -Status 'disabled')))
        Test-MPAIGOV1025 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'Status is disabled' -and $Result -notmatch 'Billing method' }
    }

    It 'skips as partial, not passing, when the only policy is of an undocumented type' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other')))
        Test-MPAIGOV1025 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match 'Studio envs' }
    }

    It 'passes when there are no spending policies' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @()))
        Test-MPAIGOV1025 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. No Copilot spending policies were found in the tenant.' }
    }

    It 'does not flag an all-users policy that has a per-user limit (issue #64)' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Default' -Kind 'all' -PerUser 5000)))
        Test-MPAIGOV1025 | Should -BeTrue
    }

    It 'skips as partial, not failed, while a policy is provisioning (issue #64)' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'New one' -Status 'provisioning')))
        Test-MPAIGOV1025 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'still provisioning' }
    }

    It 'flags an all-users policy with no per-user limit as High' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Everyone' -Kind 'all'))) 
        Test-MPAIGOV1025 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'Covers all users' }
    }

    It 'flags a disabled policy, missing billing method and low per-user cap' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Odd' -Status 'disabled' -PerUser 500 -Billing @('notSpecified')))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1$', [pscustomobject]@{ id = 'g1' })
        )
        Test-MPAIGOV1025 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -match 'Status is disabled' -and $Result -match 'Billing method not set' -and $Result -match 'below 2000'
        }
    }

    It 'flags an enabled group-scoped policy with no per-user limit as Medium (per-user caps are standard)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Open' -PerUser 'unlimited'))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1$', [pscustomobject]@{ id = 'g1' })
        )
        Test-MPAIGOV1025 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Open \| Medium \| No per-user limit' }
    }

    It 'does not add the per-user finding to a disabled group-scoped policy' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Off' -Status 'disabled' -PerUser 'unlimited'))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1$', [pscustomobject]@{ id = 'g1' })
        )
        Test-MPAIGOV1025 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Status is disabled' -and $Result -notmatch 'No per-user limit' }
    }

    It 'flags a group policy with no group, and one whose group was deleted' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(
                    (New-AIGovPolicy -Id 'p1' -Name 'Empty scope' -PerUser 5000),
                    (New-AIGovPolicy -Id 'p2' -Name 'Ghost group' -PerUser 5000)))
            , @('spendingPolicies/p1/.*assignedGroups$', @())
            , @('spendingPolicies/p2/.*assignedGroups$', @([pscustomobject]@{ id = 'gone' }))
            , @('^groups/gone$', 'throw:Response status code does not indicate success: 404 (Not Found).')
        )
        Test-MPAIGOV1025 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Empty scope.*No group linked' -and $Result -match 'Linked group gone no longer exists'
        }
    }

    It 'reports an unreadable group instead of calling it deleted' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Pilot' -PerUser 5000))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1$', 'throw:Service unavailable')
        )
        Test-MPAIGOV1025 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match "couldn't be read" -and $SkippedCustomReason -notmatch 'no longer exists'
        }
    }

    It 'honours MinPerUserCredits' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Pilot' -PerUser 1500))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1$', [pscustomobject]@{ id = 'g1' })
        )
        Test-MPAIGOV1025 -MinPerUserCredits 1000 | Should -BeTrue
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1025 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
