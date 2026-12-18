BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1070.ps1"

    $script:AiAdmin = 'd2562ede-74db-457e-a7b6-544e236ebb61'
    $script:AgentIdDeveloper = 'adb2368d-a9be-41b5-8667-d96778e081b0'
    $script:AgentGroup = '11111111-1111-1111-1111-111111111111'
    $script:PolicyGroup = '22222222-2222-2222-2222-222222222222'

    function New-Review([string]$Query, [string]$Status = 'InProgress') {
        @{ id = [guid]::NewGuid().Guid; status = $Status; scope = @{ query = $Query } }
    }

    # AI Administrator has one holder; one agent group and one spending policy group exist; no agent identities.
    function Set-ReviewRoute([object[]]$Reviews, [object[]]$Extra = @()) {
        Set-AIGovGraphRoute ($Extra + @(
                , @('^identityGovernance/accessReviews/definitions$', $Reviews)
                , @('assignmentPolicies$', @())
                , @('roleAssignmentScheduleInstances$', @(@{ id = 'a1' }), $AiAdmin)
                , @('roleAssignmentScheduleInstances$', @())
                , @('roleEligibilityScheduleInstances$', @())
                , @('^copilot/admin/catalog/packages$', @(@{ id = 'p1'; displayName = 'HR agent'; elementTypes = @('DeclarativeCopilots'); availableTo = 'allowedForSome'; isBlocked = $false }))
                , @('^copilot/admin/catalog/packages/p1$', @{ allowedUsersAndGroups = @(@{ resourceType = 'group'; resourceId = $AgentGroup }) })
                , @('^copilot/costManagement/spendingPolicies$', @(@{ '@odata.type' = '#microsoft.graph.selectedGroupsSpendingPolicy'; id = 's1'; displayName = 'Pilot budget'; status = 'enabled' }))
                , @('assignedGroups$', @(@{ id = $PolicyGroup; displayName = 'Budget users' }))
                , @('^groups/', @{ displayName = 'HR agent users' })
                , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @{ value = @() })
            ))
    }

    function Get-CoveringReview {
        New-Review "/roleManagement/directory/roleDefinitions/$AiAdmin"
        New-Review "/groups/$AgentGroup/transitiveMembers"
        @{ status = 'InProgress'; scope = @{ resourceScopes = @(@{ query = "/groups/$PolicyGroup" }) } }
    }
}

Describe 'Test-MPAIGOV1070' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Get-MtLicenseInformation { 'P2' }
    }

    It 'passes when an active review covers the role and both groups' {
        Set-ReviewRoute @(Get-CoveringReview)
        Test-MPAIGOV1070 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. 1 AI administration role\(s\) with assignments and 2 agent-related group\(s\) are covered' }
    }

    It 'fails and lists the role and groups when there are no reviews' {
        Set-ReviewRoute @()
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'AI Administrator \| Directory role' -and
            $Result -match 'HR agent users' -and $Result -match 'Budget users .*Spending policy group \| Pilot budget'
        }
    }

    It 'does not require a review for a role nobody holds' {
        Set-ReviewRoute @()
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -notmatch 'Agent Registry Administrator' }
    }

    It 'fails for an agent access package policy that never expires' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(
            , @('assignmentPolicies$', @(@{ displayName = 'Agents'; allowedTargetScope = 'allDirectoryAgentIdentities'; expiration = @{ type = 'noExpiration' }; accessPackage = @{ displayName = 'Data access' } }))
        )
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Data access / Agents' }
    }

    It 'reports an access package policy for all agent identities without reading agent identities (issue #121)' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(
            , @('assignmentPolicies$', @(@{ displayName = 'Agents'; allowedTargetScope = 'allDirectoryAgentIdentities'; expiration = @{ type = 'afterDuration' }; accessPackage = @{ displayName = 'Data access' } }))
            , @('agentIdentity$', 'throw:agent identities should not be read')
        )
        Test-MPAIGOV1070 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'policies for all agent identities: Data access / Agents' }
    }

    It 'fails when agent identities exist and no policy targets all agent identities (issue #121)' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(
            , @('assignmentPolicies$', @(@{ displayName = 'Apps'; allowedTargetScope = 'allDirectoryServicePrincipals'; expiration = @{ type = 'afterDuration' }; accessPackage = @{ displayName = 'Data access' } }))
            , @('agentIdentity$', @{ value = @(@{ id = 'agent1' }) })
        )
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'All agent identities \| No access package policy for all agent identities' -and
            $Result -match '1 policy\(ies\) for all service principals'
        }
    }

    It 'does not require the policy when the tenant has no agent identities (issue #121)' {
        Set-ReviewRoute @(Get-CoveringReview)
        Test-MPAIGOV1070 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '^Well done' -and $Result -match 'The tenant has no agent identities' }
    }

    It 'skips as partial when agent identities cannot be read (issue #121)' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('agentIdentity$', 'throw:403 Forbidden'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check.*agent identities'
        }
    }

    It 'skips as partial when access package policies cannot be read (issue #121)' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('assignmentPolicies$', 'throw:403 Forbidden'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check.*access package assignment policies'
        }
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'agentIdentity' }
    }

    It 'requires a review for Agent ID Developer when someone holds it (issue #66)' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('roleEligibilityScheduleInstances$', @(@{ id = 'e1' }), $AgentIdDeveloper))
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Agent ID Developer \| Directory role' -and $Result -notmatch 'AI Administrator \|'
        }
    }

    It 'ignores completed reviews and guest-only reviews' {
        Set-ReviewRoute @(
            New-Review "/roleManagement/directory/roleDefinitions/$AiAdmin" 'Completed'
            New-Review "/groups/$AgentGroup/transitiveMembers/?`$filter=(userType eq 'Guest')"
            New-Review "/groups/$PolicyGroup/transitiveMembers"
        )
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'AI Administrator' -and $Result -match 'HR agent users' -and $Result -notmatch 'Budget users'
        }
    }

    It 'skips without Entra ID P2 or ID Governance' {
        Mock Get-MtLicenseInformation { 'P1' }
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotLicensedEntraIDP2OrGovernance' }
    }

    It 'skips NotAuthorized when reviews cannot be read' {
        Set-AIGovGraphRoute @(, @('accessReviews', 'throw:403 Forbidden'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AccessReview\.Read\.All' }
    }

    It 'skips with an error when reviews fail for another reason' {
        Set-AIGovGraphRoute @(, @('accessReviews', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'skips with an error when the license cannot be read' {
        Mock Get-MtLicenseInformation { throw 'Could not read subscribed SKUs' }
        Set-AIGovGraphRoute @()
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
        Should -Invoke Invoke-MtGraphRequest -Times 0
    }

    It 'still fails when a source cannot be read, and names it' {
        Set-ReviewRoute @() -Extra @(, @('spendingPolicies', 'throw:403 Forbidden'))
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -cmatch 'AI Administrator \| Directory role' -and $Result -cmatch "Couldn't read: spending policy groups\. These aren't reflected in this result\.$"
        }
    }

    It 'does not ask for a review of a deleted assignment group' {
        Set-ReviewRoute @(
            New-Review "/roleManagement/directory/roleDefinitions/$AiAdmin"
            @{ status = 'InProgress'; scope = @{ resourceScopes = @(@{ query = "/groups/$PolicyGroup" }) } }
        ) -Extra @(, @('^groups/', 'throw:Request_ResourceNotFound: 404'))
        Test-MPAIGOV1070 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\.' }
    }

    It 'falls back to roleAssignments when role assignment schedules cannot be read' {
        Set-ReviewRoute @(
            New-Review "/groups/$AgentGroup/transitiveMembers"
            @{ status = 'InProgress'; scope = @{ resourceScopes = @(@{ query = "/groups/$PolicyGroup" }) } }
        ) -Extra @(
            , @('roleAssignmentScheduleInstances$', 'throw:PIM is not available')
            , @('roleAssignments$', @(@{ id = 'a1' }), $AiAdmin)
            , @('roleAssignments$', @())
        )
        Test-MPAIGOV1070 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '\| AI Administrator \| Directory role \|' -and $Result -cnotmatch "Couldn't read" }
        Should -Invoke Invoke-MtGraphRequest -Times 4 -Exactly -ParameterFilter { [string]$RelativeUri[0] -eq 'roleManagement/directory/roleAssignments' }
    }

    It 'skips as partial when eligible role assignments cannot be read' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('roleEligibilityScheduleInstances$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' -and
            $SkippedCustomReason -cmatch 'eligible assignments of AI Administrator' -and $SkippedCustomReason -cmatch '; assignments of Agent ID Administrator'
        }
    }

    It 'skips as partial when a package cannot be read' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('^copilot/admin/catalog/packages/p1$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*1 agent or tool package\(s\)' }
    }

    It 'skips as partial when the package catalog cannot be read' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('^copilot/admin/catalog/packages$', 'throw:403 Forbidden'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*agent and tool assignment groups \(package catalog\)' }
    }

    It 'skips as partial, not pass, when a source cannot be read' {
        Set-ReviewRoute @(Get-CoveringReview) -Extra @(, @('spendingPolicies', 'throw:403 Forbidden'))
        Test-MPAIGOV1070 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check.*spending policy groups'
        }
    }
}
