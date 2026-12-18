# Dev-only Pester unit tests for Test-MPAIGOV1027. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCostManagementSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1027.ps1"

    $script:Policy = New-AIGovPolicy -Id 'p1' -Name 'Pilot'
    function Get-GroupRoutes([object]$Group, [object[]]$Nested = @(), [object[]]$Members = @([pscustomobject]@{ id = 'u1' })) {
        # The members read uses -DisablePaging, which returns the response body, not the items.
        $MemberPage = [pscustomobject]@{ '@odata.context' = 'ctx'; value = @($Members) }
        @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1/members/microsoft\.graph\.group$', $Nested)
            , @('^groups/g1/members$', $MemberPage)
            , @('^groups/g1$', $Group)
        )
    }
}

Describe 'Test-MPAIGOV1027' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes for a populated, assigned security group' {
        Set-AIGovGraphRoute (Get-GroupRoutes ([pscustomobject]@{ id = 'g1'; displayName = 'Pilot'; groupTypes = @(); securityEnabled = $true }))
        Test-MPAIGOV1027 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Well done' -and $Result -ceq 'Well done. All 1 group(s) behind enabled spending policies are populated security groups without nesting.'
        }
    }

    It 'passes when no enabled policy is group-scoped' {
        Set-AIGovGraphRoute @(, @('^copilot/costManagement/spendingPolicies$', @((New-AIGovPolicy -Id 'all' -Name 'Everyone' -Kind 'all'), (New-AIGovPolicy -Id 'off' -Name 'Off' -Status 'disabled'))))
        Test-MPAIGOV1027 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. No enabled, group-scoped Copilot spending policies were found in the tenant.' }
    }

    It 'skips as partial, not passing, when the only enabled policy is of an undocumented type' {
        Set-AIGovGraphRoute @(, @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other')))
        Test-MPAIGOV1027 | Should -BeNullOrEmpty
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match 'Studio envs \(not judged: policy type undocumentedSpendingPolicy'
        }
    }

    It 'judges the group-scoped policy and lists a policy of an undocumented type' {
        $Routes = Get-GroupRoutes ([pscustomobject]@{ id = 'g1'; displayName = 'Pilot'; groupTypes = @(); securityEnabled = $true })
        $Routes[0] = @('^copilot/costManagement/spendingPolicies$', @($script:Policy, (New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other')))
        Set-AIGovGraphRoute $Routes
        Test-MPAIGOV1027 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'spendingPolicies/r1/' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 group\(s\)' -and $Result -match 'Studio envs \(not judged' }
    }

    It 'flags a Microsoft 365 group, nesting and an empty group' {
        Set-AIGovGraphRoute (Get-GroupRoutes `
            ([pscustomobject]@{ id = 'g1'; displayName = 'Team'; groupTypes = @('Unified'); securityEnabled = $false }) `
            @([pscustomobject]@{ id = 'g2'; displayName = 'Inner' }) @())
        Test-MPAIGOV1027 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Microsoft 365 group' -and $Result -match 'nested groups: Inner' -and $Result -match 'Group is empty'
        }
    }

    It 'passes with an Info note for a dynamic security group' {
        Set-AIGovGraphRoute (Get-GroupRoutes ([pscustomobject]@{ id = 'g1'; displayName = 'All sales'; groupTypes = @('DynamicMembership'); securityEnabled = $true }))
        Test-MPAIGOV1027 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Info' -and $Result -match 'Dynamic group' }
    }

    It 'flags only an empty group (issue #125)' {
        Set-AIGovGraphRoute (Get-GroupRoutes ([pscustomobject]@{ id = 'g1'; displayName = 'Empty'; groupTypes = @(); securityEnabled = $true }) @() @())
        Test-MPAIGOV1027 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Group is empty' }
    }

    It 'skips as partial when the members response has no value (issue #125)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1/members/microsoft\.graph\.group$', @())
            , @('^groups/g1/members$', ([pscustomobject]@{ error = 'unexpected' }))
            , @('^groups/g1$', ([pscustomobject]@{ id = 'g1'; displayName = 'Pilot'; groupTypes = @(); securityEnabled = $true }))
        )
        Test-MPAIGOV1027 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' }
    }

    It 'leaves a deleted group to MP.AIGOV.1025' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('^groups/g1', 'throw:404 Not Found')
        )
        Test-MPAIGOV1027 | Should -BeTrue
    }

    It 'skips with Error when no assigned groups can be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('assignedGroups$', 'throw:Service unavailable')
        )
        Test-MPAIGOV1027 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -ceq "Couldn't read the assigned groups for any enabled group-scoped spending policy."
        }
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1027 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    # Regression: confirmed live against the test tenant that $select=id alone on this beta
    # navigation property 404s, even though the exact same request with two or more fields succeeds.
    It 'asks for more than just id when reading assignedGroups' {
        Set-AIGovGraphRoute (Get-GroupRoutes ([pscustomobject]@{ id = 'g1'; displayName = 'Pilot'; groupTypes = @(); securityEnabled = $true }))
        Test-MPAIGOV1027 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -ParameterFilter {
            ([string]$RelativeUri[0]) -match 'assignedGroups$' -and @($Select).Count -gt 1 -and $Select -contains 'id'
        }
    }
}
