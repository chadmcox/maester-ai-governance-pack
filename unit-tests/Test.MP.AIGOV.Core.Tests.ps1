BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingLimit.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCostManagementSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    foreach ($Id in '1002', '1004', '1009', '1013', '1014') {
        . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.$Id.ps1"
    }
}

Describe 'Test-MPAIGOV1002' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'reads the pending request queue and reports only blocked pending packages, escaping their names (issue #77)' {
        # Real Pester sends a call that no filtered mock matches elsewhere, so give the tool query a default.
        Mock Invoke-MtGraphRequest {}
        Mock Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'copilot/admin/catalog/packages' -and $Filter -eq "requestStatus eq 'pending'" } {
            [pscustomobject]@{ id = 'pending'; displayName = 'Agent | <Review>'; isBlocked = $true; requestStatus = 'pending'; requestType = 'access' }
            [pscustomobject]@{ id = 'allowed'; isBlocked = $false; requestStatus = 'pending' }
        }
        Test-MPAIGOV1002 | Should -BeFalse
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $Filter -eq "requestStatus eq 'pending'" }
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $Filter -eq "requestStatus eq 'pending' and elementTypes/any(e:e eq 'AgentConnectors')" }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 1 blocked' -and $Result -match 'Agent &#124; &lt;Review&gt;'
        }
    }

    It 'fails on a blocked MCP-only package that only the tool query returns (issue #118)' {
        Mock Invoke-MtGraphRequest { if ($Filter -match 'AgentConnectors') { [pscustomobject]@{ id = 'mcp'; displayName = 'MCP server'; isBlocked = $true; requestStatus = 'pending' } } }
        Test-MPAIGOV1002 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 blocked' -and $Result -match '\| mcp \|' }
    }

    It 'counts a package returned by both queries once' {
        Mock Invoke-MtGraphRequest { [pscustomobject]@{ id = 'both'; isBlocked = $true; requestStatus = 'pending' } }
        Test-MPAIGOV1002 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 blocked' }
    }

    It 'skips as partial when the tool query fails and nothing was found (issue #118)' {
        Mock Invoke-MtGraphRequest { if ($Filter -match 'AgentConnectors') { throw '503 Service unavailable' } }
        Test-MPAIGOV1002 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' }
    }

    It 'does not treat approved or rejected requests as open' {
        Mock Invoke-MtGraphRequest {
            foreach ($Status in 'approved', 'rejected', '') {
                [pscustomobject]@{ id = "p-$Status"; isBlocked = $true; requestStatus = $Status }
            }
        }
        Test-MPAIGOV1002 | Should -BeTrue
    }

    It 'reads both request queues without $select, which Graph rejects on a request filter (issue #175)' {
        Mock Invoke-MtGraphRequest { @() }
        Test-MPAIGOV1002 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 2 -Exactly
        Should -Invoke Invoke-MtGraphRequest -Times 0 -Exactly -ParameterFilter { $Select }
    }

    It 'passes an empty request queue' {
        Mock Invoke-MtGraphRequest { @() }
        Test-MPAIGOV1002 | Should -BeTrue
    }

    It 'skips NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw '403 Forbidden' }
        Test-MPAIGOV1002 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}

Describe 'Test-MPAIGOV1014 owner permission' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'names GroupMember.Read.All when listing owners is denied (issue #84)' {
        Mock Invoke-MtGraphRequest {
            $Uri = [string]$RelativeUri[0]
            if ($Uri -match '/owners$') { throw '403 Forbidden' }
            if ($Uri -match 'assignedGroups$') { return [pscustomobject]@{ id = 'g1'; displayName = 'Group'; description = 'Pilot' } }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.selectedGroupsSpendingPolicy'; id = 'p1'; displayName = 'Pilot'; status = 'enabled' }
        }
        Test-MPAIGOV1014 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'GroupMember\.Read\.All' }
    }
}

Describe 'Test-MPAIGOV1004' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'checks sponsors and owners on identities, blueprints and blueprint principals' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft.graph.agentIdentity$', @(@{ id = 'a'; displayName = 'Agent' }))
            , @('^servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal$', @(@{ id = 'p'; displayName = 'Principal' }))
            , @('^applications/microsoft.graph.agentIdentityBlueprint$', @(@{ id = 'b'; displayName = 'Blueprint' }))
            , @('/sponsors$', @(@{ id = 'sponsor' }))
            , @('/owners$', @())
        )
        Test-MPAIGOV1004 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 3 Agent ID' -and
            $Result -match 'Agent Identity' -and $Result -match 'Blueprint Principal' -and $Result -match 'Agent Blueprint'
        }
    }

    It 'passes when the single sponsor has an owner alongside them' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft.graph.agentIdentity$', @(@{ id = 'a' }))
            , @('^(applications|servicePrincipals)/microsoft.graph.agentIdentityBlueprint', @())
            , @('/sponsors$', @(@{ id = 'sponsor' }))
            , @('/owners$', @(@{ id = 'owner' }))
        )
        Test-MPAIGOV1004 | Should -BeTrue
    }
}

Describe 'Test-MPAIGOV1009' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Get-Date { [datetime]::new(2026, 12, 8, 12, 0, 0, [DateTimeKind]::Utc) }
    }

    It 'flags secrets and certificates inside the warning window but excludes expired and later credentials' {
        Mock Invoke-MtGraphRequest {
            @{
                id = 'b'; displayName = 'Blueprint'; appId = 'app'
                passwordCredentials = @(
                    @{ keyId = 'near'; endDateTime = '2026-12-09T12:00:00Z' }
                    @{ keyId = 'expired'; endDateTime = '2026-12-07T12:00:00Z' }
                    @{ keyId = 'later'; endDateTime = '2027-01-08T12:00:00Z' }
                )
                keyCredentials = @(@{ keyId = 'boundary'; endDateTime = '2027-01-07T12:00:00Z' })
            }
        }
        Test-MPAIGOV1009 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and
            $Result -match 'Found 2 Agent Identity' -and $Result -match 'Secret' -and $Result -match 'Certificate' -and
            $Result -notmatch '\| expired \|' -and $Result -notmatch '\| later \|'
        }
    }

    It 'honors a shorter warning window' {
        Mock Invoke-MtGraphRequest { @{ id = 'b'; passwordCredentials = @(@{ endDateTime = '2026-12-18T12:00:00Z' }) } }
        Test-MPAIGOV1009 -WarningDays 7 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Result -ceq 'Well done. No Agent Identity Blueprint client secret or certificate is nearing expiration (within 7 days).'
        }
    }

    It 'passes when there are no blueprints' {
        Mock Invoke-MtGraphRequest { @() }
        Test-MPAIGOV1009 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. No Agent Identity Blueprints were found in the tenant.' }
    }
}

Describe 'Test-MPAIGOV1013' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'skips as partial when a period limit cannot be read (issue #69)' {
        Mock Invoke-MtGraphRequest {
            $Policy = New-AIGovPolicy 'p1' 'Unknown'
            $Policy.periodLimit = $null
            $Policy
        }
        Test-MPAIGOV1013 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'periodLimit' }
    }


    It 'reports enabled unlimited policies but not disabled policies or finite ceilings' {
        Mock Invoke-MtGraphRequest {
            New-AIGovPolicy 'unlimited' 'Uncapped'
            New-AIGovPolicy 'disabled' 'Disabled' -Status disabled
            $Limited = New-AIGovPolicy 'limited' 'Capped'
            $Limited.periodLimit = New-AIGovLimit 100
            $Limited
        }
        Test-MPAIGOV1013 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'Found 1 enabled' }
    }

    It 'passes when there are no policies' {
        Mock Invoke-MtGraphRequest { @() }
        Test-MPAIGOV1013 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. No Copilot spending policies were found in the tenant.' }
    }

    It 'judges a policy of an undocumented type by its period limit' {
        Mock Invoke-MtGraphRequest {
            $Other = New-AIGovPolicy 'r1' 'Studio envs' -Kind other
            $Other.perUserLimit = $null
            $Other
        }
        Test-MPAIGOV1013 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 1 enabled' -and $Result -match '\(none returned for type undocumentedSpendingPolicy\)'
        }
    }

    It 'skips as partial, not passing, when the only enabled policy is of an undocumented type with no period limit' {
        Mock Invoke-MtGraphRequest {
            $Other = New-AIGovPolicy 'r1' 'Studio envs' -Kind other
            $Other.periodLimit = $null
            $Other
        }
        Test-MPAIGOV1013 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and
            $SkippedCustomReason -match 'Studio envs \(not judged: policy type undocumentedSpendingPolicy isn&#39;t documented in the Graph API' 
        }
    }

    It 'passes and lists an undocumented policy with no period limit when a documented policy was judged' {
        Mock Invoke-MtGraphRequest {
            $Limited = New-AIGovPolicy 'limited' 'Capped'
            $Limited.periodLimit = New-AIGovLimit 100
            $Limited
            $Other = New-AIGovPolicy 'r1' 'Studio envs' -Kind other
            $Other.periodLimit = $null
            $Other
        }
        Test-MPAIGOV1013 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -cmatch '^Well done\. Every enabled Copilot spending policy has a credit ceiling\. 1 enabled policy\(ies\) returned no readable periodLimit and weren''t judged: Studio envs'
        }
    }

    It 'passes when every enabled policy has a credit ceiling' {
        Mock Invoke-MtGraphRequest {
            $Limited = New-AIGovPolicy 'limited' 'Capped'
            $Limited.periodLimit = New-AIGovLimit 100
            $Limited
            New-AIGovPolicy 'disabled' 'Disabled' -Status disabled
        }
        Test-MPAIGOV1013 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. Every enabled Copilot spending policy has a credit ceiling.' }
    }
}

Describe 'Test-MPAIGOV1014' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'deduplicates groups shared by policies and reports too few owners or no description' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-AIGovPolicy 'p1' 'One'), (New-AIGovPolicy 'p2' 'Two')))
            , @('/assignedGroups$', @(@{ id = 'g'; displayName = 'Audience'; description = '' }))
            , @('^groups/g/owners$', @(@{ id = 'owner' }))
        )
        Test-MPAIGOV1014 | Should -BeFalse
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { [string]$RelativeUri[0] -eq 'groups/g/owners' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Found 1 group' -and $Result -match 'One, Two|Two, One' }
    }

    It 'honors the requested owner minimum for a described group' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-AIGovPolicy 'p1' 'One')))
            , @('/assignedGroups$', @(@{ id = 'g'; description = 'Approved spending audience' }))
            , @('^groups/g/owners$', @(@{ id = 'owner' }))
        )
        Test-MPAIGOV1014 -MinOwnerCount 1 | Should -BeTrue
        Test-MPAIGOV1014 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Result -ceq 'Well done. Every group backing a spending policy has at least 1 owner(s) and a description.'
        }
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Low' -and $Result -cmatch '^Found 1 group\(s\) backing a spending policy with fewer than 2 owner\(s\) or no description\.' -and
            $Result -cmatch '\| g \| \(unnamed\) \| 1 \| True \| One \|'
        }
    }

    It 'passes when no enabled policy is group-scoped' {
        Mock Invoke-MtGraphRequest {
            New-AIGovPolicy 'all' 'Everyone' -Kind all
            New-AIGovPolicy 'off' 'Disabled group policy' -Status disabled
        }
        Test-MPAIGOV1014 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -ceq 'Well done. No group-scoped Copilot spending policies were found in the tenant.' }
    }

    It 'skips as partial, not passing, when the only enabled policy is of an undocumented type' {
        Mock Invoke-MtGraphRequest { New-AIGovPolicy 'r1' 'Studio envs' -Kind other }
        Test-MPAIGOV1014 | Should -BeNullOrEmpty
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' -and $SkippedCustomReason -match 'Studio envs \(not judged: policy type undocumentedSpendingPolicy'
        }
    }

    It 'judges group-scoped policies and lists an undocumented policy without reading its groups' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-AIGovPolicy 'p1' 'One'), (New-AIGovPolicy 'r1' 'Studio envs' -Kind other)))
            , @('/assignedGroups$', @(@{ id = 'g'; displayName = 'Audience'; description = 'Approved spending audience' }))
            , @('^groups/g/owners$', @(@{ id = 'o1' }, @{ id = 'o2' }))
        )
        Test-MPAIGOV1014 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'spendingPolicies/r1/' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. Every group' -and $Result -match 'Studio envs \(not judged' }
    }

    It 'skips NotAuthorized with the cost-management message when the policy list is denied' {
        Mock Invoke-MtGraphRequest { throw '403 Forbidden' }
        Test-MPAIGOV1014 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read Copilot cost-management data \(403\)"
        }
    }

    It 'skips with Error, not a pass, when reading group owners fails for another reason' {
        Set-AIGovGraphRoute @(
            , @('^copilot/costManagement/spendingPolicies$', @((New-AIGovPolicy 'p1' 'One')))
            , @('/assignedGroups$', @(@{ id = 'g'; displayName = 'Audience'; description = 'Approved spending audience' }))
            , @('^groups/g/owners$', 'throw:503 Service unavailable')
        )
        Test-MPAIGOV1014 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -cmatch '503 Service unavailable'
        }
    }
}

Describe 'Core check read failures' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It '<Function> skips rather than passing on <Message>' -ForEach @(
        foreach ($Function in 'Test-MPAIGOV1002', 'Test-MPAIGOV1004', 'Test-MPAIGOV1009', 'Test-MPAIGOV1013', 'Test-MPAIGOV1014') {
            @{ Function = $Function; Message = '403 Forbidden'; Reason = 'NotAuthorized' }
            @{ Function = $Function; Message = '503 Service unavailable'; Reason = 'Error' }
        }
    ) {
        Mock Invoke-MtGraphRequest { throw $Message }
        & $Function | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { [string]$SkippedBecause -eq $Reason }
    }
}
