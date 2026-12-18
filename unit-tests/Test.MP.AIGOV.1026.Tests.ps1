# Dev-only Pester unit tests for Test-MPAIGOV1026. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCostManagementSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingLimit.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1026.ps1"

    $script:Policy = New-AIGovPolicy -Id 'p1' -Name 'Pilot'
    $script:Alice = [pscustomobject]@{ id = 'u1'; userPrincipalName = 'alice@contoso.com'; accountEnabled = $true }
    $script:Bob = [pscustomobject]@{ id = 'u2'; userPrincipalName = 'bob@contoso.com'; accountEnabled = $true }

    function New-Threshold([double]$Value, [string]$Kind = 'percentage') {
        [pscustomobject]@{ '@odata.type' = "#microsoft.graph.$($Kind)CostManagementAlertThreshold"; value = $Value }
    }
    function Set-AlertRoute($Thresholds, $Policy = $script:Policy) {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($Policy))
            , @('emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }, [pscustomobject]@{ id = 'u2' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true; thresholds = @($Thresholds) })
            , @('^users/u1$', $script:Alice)
            , @('^users/u2$', $script:Bob)
        )
    }
}

Describe 'Test-MPAIGOV1026' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes with an alert and two active recipients' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }, [pscustomobject]@{ id = 'u2' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true; thresholds = @((New-Threshold 50), (New-Threshold 80), (New-Threshold 100)) })
            , @('^users/u1$', $script:Alice)
            , @('^users/u2$', $script:Bob)
        )
        Test-MPAIGOV1026 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. All 1 enabled spending policy(ies) alert at least two active recipients.' }
    }

    It 'lists a policy of an undocumented type with no alert settings as not judged, and passes on the documented one' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy, (New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other')))
            , @('spendingPolicies/r1/emailThresholdSettings$', 'throw:404 Not Found')
            , @('emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }, [pscustomobject]@{ id = 'u2' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true; thresholds = @((New-Threshold 50), (New-Threshold 80), (New-Threshold 100)) })
            , @('^users/u1$', $script:Alice)
            , @('^users/u2$', $script:Bob)
        )
        Test-MPAIGOV1026 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Result -cmatch '^Well done\. All 1 enabled spending policy\(ies\) alert at least two active recipients\.' -and
            $Result -match 'Studio envs \(not judged: policy type undocumentedSpendingPolicy' -and $Result -notmatch 'No email alert'
        }
    }

    It 'skips as partial, not passing, when the only enabled policy is of an undocumented type with no alert settings' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other'))
            , @('emailThresholdSettings$', 'throw:404 Not Found')
        )
        Test-MPAIGOV1026 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match 'Studio envs' }
    }

    It 'still judges the alert of a policy of an undocumented type when it returns one' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'r1' -Name 'Studio envs' -Kind 'other'))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $false })
        )
        Test-MPAIGOV1026 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'No email alert' }
    }

    It 'flags thresholds that miss the 50, 80 and 100 percent levels as Low' {
        Set-AlertRoute @(New-Threshold 80)
        Test-MPAIGOV1026 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Alert thresholds miss 50%, 100% of the limit' }
    }

    It 'converts thresholds in credits with the period limit' {
        $Capped = New-AIGovPolicy -Id 'p1' -Name 'Pilot'
        $Capped.periodLimit = New-AIGovLimit 1000
        Set-AlertRoute @((New-Threshold 500 'absolute'), (New-Threshold 800 'absolute'), (New-Threshold 1000 'absolute')) -Policy $Capped
        Test-MPAIGOV1026 | Should -BeTrue
    }

    It 'skips as partial when a threshold in credits cannot be converted (no period limit)' {
        Set-AlertRoute @((New-Threshold 500 'absolute'), (New-Threshold 80))
        Test-MPAIGOV1026 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'alert threshold levels' }
    }

    It 'turns the level rule off with an empty AlertPercentages' {
        Set-AlertRoute @(New-Threshold 80)
        Test-MPAIGOV1026 -AlertPercentages @() | Should -BeTrue
    }

    It 'flags an enabled alert whose thresholds were cleared (issue #81)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }, [pscustomobject]@{ id = 'u2' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true; thresholds = @() })
            , @('^users/u1$', $script:Alice)
            , @('^users/u2$', $script:Bob)
        )
        Test-MPAIGOV1026 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Email alert has no thresholds' }
    }

    It 'skips as a partial check when a recipient read fails and nothing was found' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }, [pscustomobject]@{ id = 'u2' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true })
            , @('^users/u1$', $script:Alice)
            , @('^users/u2$', 'throw:503 Service Unavailable')
        )
        Test-MPAIGOV1026 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' }
    }

    It 'skips as partial when the alert has no thresholds property (issue #113)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }, [pscustomobject]@{ id = 'u2' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true })
            , @('^users/u1$', $script:Alice)
            , @('^users/u2$', $script:Bob)
        )
        Test-MPAIGOV1026 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' }
    }

    It 'flags a policy with no alert (404 or isEnabled false)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy, (New-AIGovPolicy -Id 'p2' -Name 'Second')))
            , @('p1/emailThresholdSettings$', 'throw:404 Not Found')
            , @('p2/emailThresholdSettings$', [pscustomobject]@{ isEnabled = $false })
        )
        Test-MPAIGOV1026 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and ([regex]::Matches($Result, 'No email alert')).Count -eq 2
        }
    }

    It 'flags one recipient (Low), a disabled recipient and a deleted recipient (Medium)' {
        $Disabled = [pscustomobject]@{ id = 'u3'; userPrincipalName = 'carol@contoso.com'; accountEnabled = $false }
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy, (New-AIGovPolicy -Id 'p2' -Name 'Second')))
            , @('p1/emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u1' }))
            , @('p2/emailThresholdSettings/recipients$', @([pscustomobject]@{ id = 'u3' }, [pscustomobject]@{ id = 'u9' }))
            , @('emailThresholdSettings$', [pscustomobject]@{ isEnabled = $true })
            , @('^users/u1$', $script:Alice)
            , @('^users/u3$', $Disabled)
            , @('^users/u9$', 'throw:Request_ResourceNotFound')
        )
        Test-MPAIGOV1026 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Only 1 alert recipient' -and
            $Result -match 'carol@contoso.com.*Alert recipient is disabled' -and $Result -match 'u9.*no longer exists'
        }
    }

    It 'ignores disabled policies' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Off' -Status 'disabled')))
        Test-MPAIGOV1026 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. No enabled Copilot spending policies were found in the tenant.' }
    }

    It 'skips with Error when no alert settings can be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($script:Policy))
            , @('emailThresholdSettings$', 'throw:Service unavailable')
        )
        Test-MPAIGOV1026 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -ceq "Couldn't read alert settings for any enabled spending policy. 1 item(s) couldn't be read and aren't reflected in this result: Pilot."
        }
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1026 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}
