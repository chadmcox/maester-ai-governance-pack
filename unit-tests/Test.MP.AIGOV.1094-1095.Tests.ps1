# Dev-only Pester unit tests for Test-MPAIGOV1094 and Test-MPAIGOV1095. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCostManagementSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingLimit.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovUnclearName.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1094.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1095.ps1"

    function New-TierPolicy([string]$Id, [string]$Name, [int]$CreatedDaysAgo = 400, [string]$Status = 'enabled', [object]$PeriodLimit = 'unlimited') {
        $Policy = New-AIGovPolicy -Id $Id -Name $Name -Status $Status -PerUser 5000
        $Policy.periodLimit = New-AIGovLimit $PeriodLimit 'copilotCredit'
        $Policy | Add-Member -NotePropertyName createdDateTime -NotePropertyValue ([datetime]::UtcNow.AddDays(-$CreatedDaysAgo).ToString('o'))
        $Policy
    }
    function New-Service([string]$Id, [string]$State = 'enabled') { [pscustomobject]@{ serviceId = $Id; state = $State } }
    function New-OtherPolicy([string]$Id = 'r1', [string]$Name = 'Studio Envs Finance') {
        $Policy = New-TierPolicy $Id $Name
        $Policy.'@odata.type' = '#microsoft.graph.undocumentedSpendingPolicy'
        $Policy
    }
}

Describe 'Test-MPAIGOV1094' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes for a few clearly named tiers with agent services in their own policy' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Standard 20K Finance'), (New-TierPolicy 'p2' 'Code Power 50K Engineering')))
            , @('p1/serviceSettings$', @((New-Service 'cowork'), (New-Service 'workIQ'), (New-Service 'code' 'disabled')))
            , @('p2/serviceSettings$', @(New-Service 'code'))
        )
        Test-MPAIGOV1094 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done' -and $Result -match '2 policy\(ies\), 2 enabled' }
    }

    It 'flags a policy that mixes agent and developer services with productivity services as Medium' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 20K Finance'))
            , @('serviceSettings$', @((New-Service 'cowork'), (New-Service 'code')))
        )
        Test-MPAIGOV1094 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Governs code together with cowork' }
    }

    It 'flags sprawl, a generic name, a naming-convention miss and an overdue pilot as Low' {
        $Many = @(1..4 | ForEach-Object { New-TierPolicy "t$_" "Cowork Standard Tier $_ Sales" })
        $Policies = $Many + @((New-TierPolicy 'g' 'Test policy'), (New-TierPolicy 'n' 'Finance Copilot spend'), (New-TierPolicy 'pilot' 'Cowork Pilot Marketing' -CreatedDaysAgo 120))
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', $Policies)
            , @('serviceSettings$', @(New-Service 'cowork'))
        )
        Test-MPAIGOV1094 -MaxPolicies 5 -NamePatterns @('^Cowork (Light|Standard|Power|Pilot) ') | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'More than 5 spending policies' -and
            $Result -match 'Test policy \| Low \| Generic or placeholder name' -and
            $Result -match 'Finance Copilot spend \| Low \| Name does not follow' -and
            $Result -match 'Cowork Pilot Marketing \| Low \| Pilot created' -and $Result -notmatch 'Tier 1 \|'
        }
    }

    It 'does not flag a recent pilot, and MaxPilotDays 0 turns the pilot rule off' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Pilot Marketing' -CreatedDaysAgo 30), (New-TierPolicy 'p2' 'Cowork Pilot Legal Team' -CreatedDaysAgo 400)))
            , @('serviceSettings$', @(New-Service 'cowork'))
        )
        Test-MPAIGOV1094 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Legal Team \| Low \| Pilot' -and $Result -notmatch 'Marketing' }
        Test-MPAIGOV1094 -MaxPilotDays 0 | Should -BeTrue
    }

    It 'flags a service that is not on the approved list as Medium (issue #66)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 20K Finance'))
            , @('serviceSettings$', @((New-Service 'cowork'), (New-Service 'newAgentService'), (New-Service 'otherService' 'disabled')))
        )
        Test-MPAIGOV1094 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'not on the approved list: newAgentService' -and $Result -notmatch 'otherService' -and
            $Result -match 'AIGOV.ApprovedSpendingServices'
        }
    }

    It 'accepts wildcards in the approved list and checks it without a separate-services list (issue #66)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 20K Finance'))
            , @('serviceSettings$', @((New-Service 'cowork'), (New-Service 'newAgentService')))
        )
        Test-MPAIGOV1094 -SeparateServices @() -ApprovedServices 'cowork', 'new*' | Should -BeTrue
        Test-MPAIGOV1094 -SeparateServices @() -ApprovedServices 'cowork' | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'not on the approved list: newAgentService' }
    }

    It 'does not read services when both service lists are empty (issue #66)' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 20K Finance'))
            , @('serviceSettings$', 'throw:should not be read')
        )
        Test-MPAIGOV1094 -SeparateServices @() -ApprovedServices @() | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'serviceSettings' }
    }

    It 'skips as partial when a policy''s services cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 20K Finance'))
            , @('serviceSettings$', 'throw:503 Service unavailable')
        )
        Test-MPAIGOV1094 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'services' }
    }

    It 'does not fail or go partial on a policy of an undocumented type that returns no services' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Standard 20K Finance'), (New-OtherPolicy)))
            , @('p1/serviceSettings$', @(New-Service 'cowork'))
            , @('r1/serviceSettings$', @())
        )
        Test-MPAIGOV1094 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -cmatch '^Well done\. ' -and $Result -match 'Studio Envs Finance services \(not judged: policy type undocumentedSpendingPolicy'
        }
    }

    It 'skips as partial, not passing, when the only policy is of an undocumented type and its services cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-OtherPolicy))
            , @('serviceSettings$', 'throw:404 Not Found')
        )
        Test-MPAIGOV1094 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match 'Studio Envs Finance services' }
    }

    It 'still judges the services of a policy of an undocumented type when it returns them' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-OtherPolicy))
            , @('serviceSettings$', @(New-Service 'copilotStudio'))
        )
        Test-MPAIGOV1094 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'not on the approved list: copilotStudio' }
    }

    It 'skips with NotAuthorized on a 403 and with Error on another failure' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1094 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read Copilot cost-management data \(403\)" }
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('503 Service unavailable') }
        Test-MPAIGOV1094 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -ceq '503 Service unavailable' }
    }

    It 'passes when there are no policies' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @()))
        Test-MPAIGOV1094 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. No Copilot spending policies were found in the tenant.' }
    }

    It 'does not read services when AIGOV.SeparateSpendingServices is empty, or for a disabled policy' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Standard 20K Finance'), (New-TierPolicy 'p2' 'Code Power 50K Engineering' -Status 'disabled')))
            , @('serviceSettings$', 'throw:should not be read')
        )
        Test-MPAIGOV1094 -SeparateServices @() | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. ' -and $Result -cmatch '2 policy\(ies\), 1 enabled; limit 15\.$' }
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'serviceSettings$' }
    }

    It 'skips as partial when a pilot has no created date or a policy returns no enabled service' {
        $Undated = New-TierPolicy 'p1' 'Cowork Pilot Marketing'
        $Undated.createdDateTime = $null
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($Undated))
            , @('serviceSettings$', @(New-Service 'cowork' 'disabled'))
        )
        Test-MPAIGOV1094 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' -and
            $SkippedCustomReason -cmatch "2 item\(s\) couldn't be read and aren't reflected in this result: Cowork Pilot Marketing \(created date\), Cowork Pilot Marketing \(services\)\.$"
        }
    }

    It 'still fails when services cannot be read, and names them' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'g' 'Test policy'))
            , @('serviceSettings$', 'throw:503 Service unavailable')
        )
        Test-MPAIGOV1094 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -cmatch '^Found 1 spending policy structure problem' -and $Result -cmatch "1 item\(s\) couldn't be read and aren't reflected in this result: Test policy \(services\)\."
        }
    }
}

Describe 'Test-MPAIGOV1095' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'passes when every group-scoped policy is used and sized near its use' {
        # 100 credits a day for 30 days is 3,000 a month; a 6,000 limit is 2 times that.
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 6K Finance' -PeriodLimit 6000))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1'; displayName = 'Finance' }))
            , @('groupUsageRecords$', @([pscustomobject]@{ groupId = 'g1'; consumedQuantity = 100; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 30 -Exactly -ParameterFilter { [string]$RelativeUri[0] -match 'groupUsageRecords$' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq "Well done. Every judged spending policy is in use, and no period limit is more than 3 times its groups' use. 1 group-scoped policy(ies); 30 of 30 days of group usage read." }
    }

    It 'passes when no spending policy is enabled' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 6K Finance' -Status 'disabled')))
        Test-MPAIGOV1095 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. No enabled Copilot spending policies were found in the tenant.' }
    }

    It 'skips with an error when the policies fail for another reason' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('503 Service unavailable') }
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -ceq '503 Service unavailable' }
    }

    It 'skips with an error when no day of group usage can be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 6K Finance' -PeriodLimit 6000))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('groupUsageRecords$', 'throw:503 sourceUnavailable')
        )
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $Result -ceq "Couldn't read the Copilot Credit group usage report for any of the last 30 days." }
    }

    It 'skips as partial when the groups of a policy cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 6K Finance' -PeriodLimit 6000))
            , @('assignedGroups$', 'throw:503 Service unavailable')
            , @('groupUsageRecords$', @([pscustomobject]@{ groupId = 'g1'; consumedQuantity = 100; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' -and $SkippedCustomReason -cmatch 'Cowork Standard 6K Finance \(groups\)'
        }
    }

    It 'skips as partial, not sizing it, when the limit is in another unit' {
        $Policy = New-TierPolicy 'p1' 'Cowork Standard 6K Finance'
        $Policy.periodLimit = New-AIGovLimit 6000 'usd'
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @($Policy, (New-AIGovPolicy -Id 'p9' -Name 'Default' -Kind 'all' -PerUser 5000)))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('groupUsageRecords$', @([pscustomobject]@{ groupId = 'g1'; consumedQuantity = 1; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch 'Cowork Standard 6K Finance \(limit unit usd\)' -and $SkippedCustomReason -cmatch "1 all-users policy\(ies\) can't be tied to a group and weren't judged"
        }
    }

    It 'flags an idle policy (explicit zero rows) and an oversized limit as Low' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Idle Legal' -PeriodLimit 1000), (New-TierPolicy 'p2' 'Cowork Power 900K Sales' -PeriodLimit 900000)))
            , @('spendingPolicies/p1/.*assignedGroups$', @([pscustomobject]@{ id = 'g-idle'; displayName = 'Legal' }))
            , @('spendingPolicies/p2/.*assignedGroups$', @([pscustomobject]@{ id = 'g-sales'; displayName = 'Sales' }))
            , @('groupUsageRecords$', @(
                    [pscustomobject]@{ groupId = 'G-SALES'; consumedQuantity = 100; unit = 'copilotCredit' },
                    [pscustomobject]@{ groupId = 'g-idle'; consumedQuantity = 0; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 2' -and
            $Result -match 'Cowork Idle Legal.*No Copilot Credit use by its groups in the last 30 days' -and
            $Result -match 'Cowork Power 900K Sales.*The period limit is 300 times its groups'
        }
    }

    It 'does not judge a policy created during the window, and MaxLimitRatio 0 turns sizing off' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork New Team Ops' -CreatedDaysAgo 5), (New-TierPolicy 'p2' 'Cowork Power 900K Sales' -PeriodLimit 900000)))
            , @('spendingPolicies/p1/.*assignedGroups$', @([pscustomobject]@{ id = 'g-new' }))
            , @('spendingPolicies/p2/.*assignedGroups$', @([pscustomobject]@{ id = 'g-sales' }))
            , @('groupUsageRecords$', @([pscustomobject]@{ groupId = 'g-sales'; consumedQuantity = 100; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 -MaxLimitRatio 0 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "1 policy\(ies\) created in the last 30 days weren't judged" }
    }

    It 'skips as partial instead of calling a policy idle when a day cannot be read' {
        $script:Calls = 0
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Idle Legal'))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g-idle' }))
        )
        # A filtered mock is tried before the routed one, so it answers every usage day.
        Mock Invoke-MtGraphRequest -ParameterFilter { [string]$RelativeUri[0] -match 'groupUsageRecords$' } {
            $script:Calls++
            if ($script:Calls -eq 3) { throw [System.Exception]::new('503 sourceUnavailable') }
            [pscustomobject]@{ groupId = 'other'; consumedQuantity = 5; unit = 'copilotCredit' }
            [pscustomobject]@{ groupId = 'g-idle'; consumedQuantity = 0; unit = 'copilotCredit' }
        }
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match '29 of 30 days' -and $SkippedCustomReason -match 'no use on the days read'
        }
    }

    It 'does not call a policy idle or oversized when a group has no row in the report (issue #167)' {
        # The report leaves out groups with no represented usage; a missing row is unknown use, not zero.
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(
                    (New-TierPolicy 'p1' 'Cowork Standard 20K Legal' -PeriodLimit 20000),
                    (New-TierPolicy 'p2' 'Cowork Power 900K Sales' -PeriodLimit 900000),
                    (New-TierPolicy 'p3' 'Cowork Standard 6K Finance' -PeriodLimit 6000)))
            , @('spendingPolicies/p1/.*assignedGroups$', @([pscustomobject]@{ id = 'g-absent'; displayName = 'Legal' }))
            , @('spendingPolicies/p2/.*assignedGroups$', @([pscustomobject]@{ id = 'g-sales' }, [pscustomobject]@{ id = 'g-absent2' }))
            , @('spendingPolicies/p3/.*assignedGroups$', @([pscustomobject]@{ id = 'g-fin' }))
            , @('groupUsageRecords$', @(
                    [pscustomobject]@{ groupId = 'g-sales'; consumedQuantity = 100; unit = 'copilotCredit' },
                    [pscustomobject]@{ groupId = 'g-fin'; consumedQuantity = 100; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and
            $SkippedCustomReason -match "2 policy\(ies\) weren't judged because at least one of their groups has no row" -and
            $SkippedCustomReason -match 'Cowork Power 900K Sales, Cowork Standard 20K Legal' -and
            $SkippedCustomReason -notmatch 'Finance'
        }
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $Result -match 'Found' }
    }

    It 'still reports a finding and names policies with missing groups' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Standard 20K Legal' -PeriodLimit 20000), (New-TierPolicy 'p2' 'Cowork Power 900K Sales' -PeriodLimit 900000)))
            , @('spendingPolicies/p1/.*assignedGroups$', @([pscustomobject]@{ id = 'g-absent' }))
            , @('spendingPolicies/p2/.*assignedGroups$', @([pscustomobject]@{ id = 'g-sales' }))
            , @('groupUsageRecords$', @([pscustomobject]@{ groupId = 'g-sales'; consumedQuantity = 100; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 1' -and $Result -match '300 times' -and
            $Result -match "1 policy\(ies\) weren't judged.*Cowork Standard 20K Legal" -and $Result -notmatch 'No Copilot Credit use'
        }
    }

    It 'skips when the usage report returns no rows on any day' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Idle Legal'))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('groupUsageRecords$', @())
        )
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^The Copilot Credit group usage report returned no rows for the last 30 days' }
    }

    It 'skips with NotAuthorized when the usage report returns 403' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @(New-TierPolicy 'p1' 'Cowork Standard 6K Finance'))
            , @('assignedGroups$', @([pscustomobject]@{ id = 'g1' }))
            , @('groupUsageRecords$', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'CopilotCostManagement-UserData.Read.All' }
    }

    It 'skips when only all-users policies are enabled' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-AIGovPolicy -Id 'p1' -Name 'Default' -Kind 'all' -PerUser 5000)))
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No enabled group-scoped spending policy to judge\. 1 all-users policy' }
    }

    It 'skips as partial, not passing, when only policies of an undocumented type are enabled' {
        Set-AIGovGraphRoute @( , @('^copilot/costManagement/spendingPolicies$', @(New-OtherPolicy)))
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: no enabled group-scoped spending policy to judge\.' -and $SkippedCustomReason -match 'Studio Envs Finance \(not judged'
        }
    }

    It 'judges the group-scoped policy and lists a policy of an undocumented type' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-TierPolicy 'p1' 'Cowork Standard 6K Finance' -PeriodLimit 6000), (New-OtherPolicy)))
            , @('p1/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups$', @([pscustomobject]@{ id = 'g1'; displayName = 'Finance' }))
            , @('groupUsageRecords$', @([pscustomobject]@{ groupId = 'g1'; consumedQuantity = 100; unit = 'copilotCredit' }))
        )
        Test-MPAIGOV1095 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'spendingPolicies/r1/' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. Every judged spending policy is in use' -and $Result -match 'Studio Envs Finance \(not judged' }
    }

    It 'skips with NotAuthorized when the policies return 403' {
        Mock Invoke-MtGraphRequest { throw [System.Exception]::new('403 Forbidden') }
        Test-MPAIGOV1095 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read Copilot cost-management data \(403\)" }
    }
}
