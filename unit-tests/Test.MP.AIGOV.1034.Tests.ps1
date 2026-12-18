BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1034.ps1"

    function New-RoleInstance([string]$Role, [string]$Id, [string]$Upn, [string]$Type = 'user', [string]$UserType = 'Member', [string]$AssignmentType = 'Activated', $End = '2026-12-01T00:00:00Z') {
        @{
            roleDefinitionId = $Role
            principalId      = $Id
            assignmentType   = $AssignmentType
            endDateTime      = $End
            principal        = @{ '@odata.type' = "#microsoft.graph.$Type"; userPrincipalName = $Upn; displayName = $Upn; userType = $UserType }
        }
    }
    $script:AiAdmin = 'd2562ede-74db-457e-a7b6-544e236ebb61'
    $script:AgentIdAdmin = 'db506228-d27e-4b7d-95e5-295956d6615f'
    $script:RegistryAdmin = '6b942400-691f-4bf0-9d12-d8a254a2baf5'
}

Describe 'Test-MPAIGOV1034' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when every holder activated through PIM' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com'), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com'), $AgentIdAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $RegistryAdmin 'u3' 'c@contoso.com'), $RegistryAdmin)
        )
        Test-MPAIGOV1034 | Should -Be $true
    }

    It 'fails High on a permanent active assignment' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com' -AssignmentType 'Assigned' -End $null), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'permanent active assignment' }
    }

    It 'fails High on a guest holder and a service principal holder' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @(
                    (New-RoleInstance $AiAdmin 'u1' 'guest#EXT#@contoso.com' -UserType 'Guest'),
                    (New-RoleInstance $AiAdmin 's1' 'Automation app' -Type 'servicePrincipal' -UserType $null)
                ), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'guest user' -and $Result -match 'non-human principal' }
    }

    It 'reads userType explicitly when expanded principals omit it, as in the live response' {
        $Guest = New-RoleInstance $AiAdmin 'u1' 'guest@contoso.com'
        $Guest.principal.Remove('userType')
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @($Guest), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('^users/u1$', @{ id = 'u1'; userType = 'Guest' })
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'guest user' }
        Should -Invoke Invoke-MtGraphRequest -Times 1 -ParameterFilter { $RelativeUri -eq 'users/u1' -and $Select -contains 'userType' }
    }

    It 'does not claim no guests when an explicit user read omits userType' {
        $Unknown = New-RoleInstance $AiAdmin 'u1' 'user@contoso.com'
        $Unknown.principal.Remove('userType')
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @($Unknown), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('^users/u1$', @{ id = 'u1' })
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'userType'
        }
    }

    It 'fails Medium when a role has more holders than allowed' {
        $Many = 1..4 | ForEach-Object { New-RoleInstance $AiAdmin "u$_" "user$_@contoso.com" }
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', $Many, $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
        )
        Test-MPAIGOV1034 -MaxHoldersPerRole 3 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'AI Administrator \| 4' }
    }

    It 'skips as partial in fallback mode instead of claiming no assignment is permanent (issue #73)' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', 'throw:AadPremiumLicenseRequired')
            , @('roleAssignments', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com' -AssignmentType $null -End $null), $AiAdmin)
            , @('roleAssignments', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com' -AssignmentType $null -End $null), $AgentIdAdmin)
            , @('roleAssignments', @(New-RoleInstance $RegistryAdmin 'u3' 'c@contoso.com' -AssignmentType $null -End $null), $RegistryAdmin)
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match "can't tell whether"
        }
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $Result -match 'none is permanent' }
    }

    It 'still fails in fallback mode when a guest holds a role' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', 'throw:AadPremiumLicenseRequired')
            , @('roleAssignments', @(New-RoleInstance $AiAdmin 'g1' 'guest@fabrikam.com' -UserType 'Guest' -AssignmentType $null -End $null), $AiAdmin)
            , @('roleAssignments', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "can't tell permanent" }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(, @('roleAssignmentScheduleInstances', 'throw:403 Forbidden'))
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read role assignments \(403\)\. Confirm the RoleManagement\.Read\.Directory permission"
        }
    }

    It 'skips with Error when both the schedule instances and the roleAssignments fallback fail' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', 'throw:AadPremiumLicenseRequired')
            , @('roleAssignments', 'throw:503 Service unavailable')
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Invoke-MtGraphRequest -Times 0 -Exactly -ParameterFilter { $RelativeUri -eq 'roleManagement/directory/roleEligibilityScheduleInstances' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -cmatch '503 Service unavailable'
        }
    }

    It 'skips <Reason> when the explicit userType read fails with <Message>' -ForEach @(
        @{ Message = '403 Forbidden'; Reason = 'NotAuthorized' }
        @{ Message = '503 Service unavailable'; Reason = 'Error' }
    ) {
        $NoType = New-RoleInstance $AiAdmin 'u1' 'user@contoso.com'
        $NoType.principal.Remove('userType')
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @($NoType), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('^users/u1$', "throw:$Message")
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { [string]$SkippedBecause -eq $Reason -and $null -eq $Result }
    }

    It 'fails Medium for no active and five eligible holders (issue #117)' {
        $Many = 1..5 | ForEach-Object { New-RoleInstance $AiAdmin "u$_" "user$_@contoso.com" -AssignmentType $null }
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', $Many, $AiAdmin)
            , @('roleEligibilityScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'AI Administrator \| 5 \| 0 \| 5' }
    }

    It 'fails High for an eligible guest (issue #117)' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', @(New-RoleInstance $AiAdmin 'g1' 'guest@fabrikam.com' -UserType 'Guest'), $AiAdmin)
            , @('roleEligibilityScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'eligible' -and $Result -match 'guest user' }
    }

    It 'fails High for a guest member of a role-assignable group (issue #117)' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'grp1' 'AI admins' -Type 'group' -UserType $null), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', @())
            , @('^groups/grp1/transitiveMembers$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u9'; userPrincipalName = 'guest@fabrikam.com' }))
            , @('^users/u9$', @{ id = 'u9'; userType = 'Guest' })
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'guest@fabrikam\.com \| user \| active \| AI admins \| guest user' }
    }

    It 'counts group members as holders (issue #117)' {
        $Group = New-RoleInstance $AiAdmin 'grp1' 'AI admins' -Type 'group' -UserType $null
        $Users = 1..4 | ForEach-Object { @{ '@odata.type' = '#microsoft.graph.user'; id = "m$_"; userPrincipalName = "m$_@contoso.com"; userType = 'Member' } }
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @($Group), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', @())
            , @('^groups/grp1/transitiveMembers$', $Users)
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'AI Administrator \| 4 \| 4 \| 0' }
    }

    It 'skips as partial when eligible assignments cannot be read (issue #117)' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'eligible assignments' -and
            $SkippedCustomReason -cmatch "^Partial check: nothing was found in what could be read, but these couldn't be read: eligible assignments"
        }
    }

    It 'skips as partial when group members cannot be read (issue #117)' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'grp1' 'AI admins' -Type 'group' -UserType $null), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com'), $AgentIdAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $RegistryAdmin 'u3' 'c@contoso.com'), $RegistryAdmin)
            , @('roleEligibilityScheduleInstances', @())
            , @('^groups/grp1/transitiveMembers$', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'members of group AI admins' }
    }

    It 'fails Low when a role has no active or eligible holder (issue #122)' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com'), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com'), $AgentIdAdmin)
            , @('roleAssignmentScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match '1 role\(s\) with no holder' -and
            $Result -match 'Agent Registry Administrator \| No active or eligible assignment' -and $Result -notmatch '\| AI Administrator \|'
        }
    }

    It 'passes for a role whose only holder is eligible (issue #122)' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com'), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com'), $AgentIdAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', @(New-RoleInstance $RegistryAdmin 'u3' 'c@contoso.com' -AssignmentType $null), $RegistryAdmin)
            , @('roleEligibilityScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'every role has at least one holder' }
    }

    It 'fails Low when a role is held only by a group with no members (issue #122)' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com'), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com'), $AgentIdAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $RegistryAdmin 'grp1' 'Registry admins' -Type 'group' -UserType $null), $RegistryAdmin)
            , @('^groups/grp1/transitiveMembers$', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Agent Registry Administrator \| Only group\(s\) with no members: Registry admins'
        }
    }

    It 'skips as partial when eligibility cannot be read and a role has no active holder (issue #122)' {
        Set-AIGovGraphRoute @(
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com'), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AgentIdAdmin 'u2' 'b@contoso.com'), $AgentIdAdmin)
            , @('roleAssignmentScheduleInstances', @())
            , @('roleEligibilityScheduleInstances', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1034 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and
            $SkippedCustomReason -match 'No active holder was found for Agent Registry Administrator, and an eligible holder may exist'
        }
    }

    It 'reports the highest severity when an empty role and a permanent assignment are both found (issue #122)' {
        Set-AIGovGraphRoute @(
            , @('roleEligibilityScheduleInstances', @())
            , @('roleAssignmentScheduleInstances', @(New-RoleInstance $AiAdmin 'u1' 'a@contoso.com' -AssignmentType 'Assigned' -End $null), $AiAdmin)
            , @('roleAssignmentScheduleInstances', @())
        )
        Test-MPAIGOV1034 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -match 'permanent active assignment' -and $Result -match '2 role\(s\) with no holder'
        }
    }
}
