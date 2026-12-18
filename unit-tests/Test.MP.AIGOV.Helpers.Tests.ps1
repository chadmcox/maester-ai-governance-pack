# Dev-only Pester unit tests for the pack's shared helpers. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotLicenseState.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovUnclearName.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPoorDescription.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovTenantPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovNotFoundError.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovSpendingPolicyKind.ps1"
}

Describe 'Get-AIGovSpendingPolicyKind' {
    It 'recognizes the two documented types' {
        $All = Get-AIGovSpendingPolicyKind -Policy ([pscustomobject]@{ '@odata.type' = '#microsoft.graph.allUsersSpendingPolicy'; displayName = 'Everyone' })
        $All.Kind | Should -Be 'AllUsers'
        $All.Documented | Should -BeTrue
        $All.Label | Should -BeNullOrEmpty
        (Get-AIGovSpendingPolicyKind -Policy ([pscustomobject]@{ '@odata.type' = '#microsoft.graph.selectedGroupsSpendingPolicy' })).Kind | Should -Be 'SelectedGroups'
    }
    It 'treats any other type as possibly resource-based and says why it is not judged' {
        $Other = Get-AIGovSpendingPolicyKind -Policy ([pscustomobject]@{ '@odata.type' = '#microsoft.graph.someResourceSpendingPolicy'; id = 'r1'; displayName = 'Studio envs' })
        $Other.Kind | Should -Be 'Other'
        $Other.Type | Should -Be 'someResourceSpendingPolicy'
        $Other.Documented | Should -BeFalse
        $Other.Label | Should -Be "Studio envs (not judged: policy type someResourceSpendingPolicy isn't documented in the Graph API (possibly a Copilot Studio resource-based policy))"
    }
    It 'reports a policy with no @odata.type as untyped, named by its ID when it has no name' {
        $None = Get-AIGovSpendingPolicyKind -Policy ([pscustomobject]@{ id = 'r2' })
        $None.Kind | Should -Be 'Untyped'
        $None.Documented | Should -BeFalse
        $None.Label | Should -Match '^r2 \(not judged: the policy returned no @odata\.type'
    }
}

Describe 'Test-AIGovUnclearName' {
    It 'flags <Name>' -ForEach @(
        @{ Name = '' }, @{ Name = 'HR' }, @{ Name = 'Test agent' }, @{ Name = 'Demo bot' }, @{ Name = 'Sales POC' },
        @{ Name = 'New agent' }, @{ Name = 'My bot for stuff' }, @{ Name = 'Expense Agent 2' }, @{ Name = 'Expense helper (1)' },
        @{ Name = 'Do not use - old' }, @{ Name = 'Sandbox finance' }, @{ Name = 'Test (Microsoft Copilot Studio)' }
    ) {
        Test-AIGovUnclearName -Name $Name | Should -BeTrue
    }

    It 'accepts <Name>' -ForEach @(
        @{ Name = 'Contoso Expense Assistant' }, @{ Name = 'Contest Entry Helper' }, @{ Name = 'HR Policy Agent (Microsoft Copilot Studio)' }
    ) {
        Test-AIGovUnclearName -Name $Name | Should -BeFalse
    }
}

Describe 'Test-AIGovPoorDescription' {
    It 'flags empty, short and name-only descriptions' {
        Test-AIGovPoorDescription -Description '' -Name 'X' | Should -BeTrue
        Test-AIGovPoorDescription -Description 'Does things' -Name 'X' | Should -BeTrue
        Test-AIGovPoorDescription -Description 'Contoso Expense Assistant' -Name 'Contoso Expense Assistant' | Should -BeTrue
    }
    It 'accepts a real description' {
        Test-AIGovPoorDescription -Description 'Answers expense policy questions for Finance.' -Name 'Expense Agent' | Should -BeFalse
    }
}

Describe 'Get-AIGovPackageKind' {
    It 'classifies <Types> as <Kind>' -ForEach @(
        @{ Types = @('DeclarativeAgent'); Kind = 'Agent' }, @{ Types = @('Bots', 'Tabs'); Kind = 'Agent' },
        @{ Types = @('MCPServers'); Kind = 'Tool' }, @{ Types = @('AgentSkills'); Kind = 'Tool' }, @{ Types = @('AgentConnectors'); Kind = 'Tool' },
        @{ Types = @('OfficeAddIns'); Kind = 'App' }, @{ Types = @(); Kind = 'App' },
        @{ Types = @('DeclarativeCopilots'); Kind = 'Agent' }, @{ Types = @('DeclarativeCopilots', 'StaticTabs'); Kind = 'Agent' },
        @{ Types = @('AgentMetadatas'); Kind = 'Agent' }, @{ Types = @('SuperAppAgent'); Kind = 'Agent' },
        @{ Types = @('DeclarativeCopilots', 'AgentConnectors', 'MCPServers'); Kind = 'Tool' },
        @{ Types = @('ComposeExtensions', 'StaticTabs'); Kind = 'App' }
    ) {
        Get-AIGovPackageKind -ElementTypes $Types | Should -Be $Kind
    }
}

Describe 'Test-AIGovTenantPackage' {
    It 'treats Microsoft and third-party packages as not built in the tenant' {
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ type = 'firstParty' }) | Should -BeFalse
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ type = 'thirdParty' }) | Should -BeFalse
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ type = 'external' }) | Should -BeFalse
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ type = 'shared' }) | Should -BeTrue
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ type = 'lineOfBusiness' }) | Should -BeTrue
    }
    It 'falls back to the publisher when type is missing' {
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ publisher = 'Microsoft Corporation' }) | Should -BeFalse
        Test-AIGovTenantPackage -Package ([pscustomobject]@{ publisher = 'Contoso' }) | Should -BeTrue
    }
}

Describe 'Test-AIGovCustomPackage' {
    It 'treats firstParty as Microsoft and anything else as custom' {
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ type = 'firstParty' }) | Should -BeFalse
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ type = 'thirdParty' }) | Should -BeTrue
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ type = 'lineOfBusiness' }) | Should -BeTrue
    }
    It 'falls back to the publisher when type is missing' {
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ publisher = 'Microsoft Corporation' }) | Should -BeFalse
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ publisher = 'Contoso' }) | Should -BeTrue
    }
}

Describe 'ConvertTo-AIGovUtcDate' {
    It 'handles strings, datetimes and empty values' {
        (ConvertTo-AIGovUtcDate -Value '2026-01-02T03:04:05Z').ToString('yyyy-MM-ddTHH:mm:ss') | Should -Be '2026-01-02T03:04:05'
        (ConvertTo-AIGovUtcDate -Value ([datetime]::new(2026, 1, 2, 3, 4, 5, [System.DateTimeKind]::Utc))).Day | Should -Be 2
        ConvertTo-AIGovUtcDate -Value $null | Should -BeNullOrEmpty
        ConvertTo-AIGovUtcDate -Value '' | Should -BeNullOrEmpty
        ConvertTo-AIGovUtcDate -Value 'not a date' | Should -BeNullOrEmpty
    }
}

Describe 'Test-AIGovNotFoundError' {
    It 'tells a 404 apart from other failures' {
        Test-AIGovNotFoundError -ErrorRecord ([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('Response status code does not indicate success: 404 (Not Found).'), 'x', 'NotSpecified', $null)) | Should -BeTrue
        Test-AIGovNotFoundError -ErrorRecord ([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('403 Forbidden'), 'x', 'NotSpecified', $null)) | Should -BeFalse
        Test-AIGovNotFoundError -ErrorRecord ([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('Service unavailable'), 'x', 'NotSpecified', $null)) | Should -BeFalse
    }
}

Describe 'Test-AIGovPackageUserAccessible' {
    It 'treats <Label> as out of reach' -ForEach @(
        @{ Label = 'a blocked package'; Package = [pscustomobject]@{ isBlocked = $true; availableTo = 'allowedForAll' } },
        @{ Label = 'a blocked package (string flag)'; Package = [pscustomobject]@{ isBlocked = 'true'; availableTo = 'allowedForSome' } },
        @{ Label = 'a package allowed for no one'; Package = [pscustomobject]@{ isBlocked = $false; availableTo = 'allowedForNone' } },
        @{ Label = 'a null package'; Package = $null }
    ) {
        Test-AIGovPackageUserAccessible -Package $Package | Should -BeFalse
    }

    It 'treats <Label> as reachable' -ForEach @(
        @{ Label = 'allowed for all'; Package = [pscustomobject]@{ isBlocked = $false; availableTo = 'allowedForAll' } },
        @{ Label = 'allowed for some'; Package = [pscustomobject]@{ isBlocked = $false; availableTo = 'allowedForSome' } },
        @{ Label = 'missing isBlocked and availableTo'; Package = [pscustomobject]@{ id = 'p1' } }
    ) {
        Test-AIGovPackageUserAccessible -Package $Package | Should -BeTrue
    }
}

Describe 'Shared helper defects (issue #62)' {
    BeforeAll {
        . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
        . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotLicenseState.ps1"
    }

    It 'does not let a display name render as a link' {
        ConvertTo-AIGovMarkdownCell -Text '[Sign in](https://evil.example) `x` *y* a|b' | Should -Be '\[Sign in\](https://evil.example) \`x\` \*y\* a&#124;b'
        ConvertTo-AIGovMarkdownCell -Text 'CONTOSO\[x]' | Should -Be 'CONTOSO\\\[x\]'
    }

    It 'treats a 404 as not found but not a bad request about a missing property' {
        Test-AIGovNotFoundError -ErrorRecord "Resource 'abc' does not exist or one of its queried reference-property objects are not present." | Should -BeTrue
        Test-AIGovNotFoundError -ErrorRecord 'Response status code does not indicate success: 404 (Not Found).' | Should -BeTrue
        Test-AIGovNotFoundError -ErrorRecord "400 BadRequest: Property 'owners' does not exist as a declared property." | Should -BeFalse
    }

    It 'does not call <Name> unclear' -ForEach @(
        @{ Name = 'Demographics Analyst' }, @{ Name = 'Testimonial Collector' }, @{ Name = 'Contoso Agent 365' }
    ) {
        Test-AIGovUnclearName -Name $Name | Should -BeFalse
    }

    It 'still calls <Name> unclear' -ForEach @(
        @{ Name = 'TestBot' }, @{ Name = 'Testing flow' }, @{ Name = 'Demonstration' }, @{ Name = 'Agent 3650' }
    ) {
        Test-AIGovUnclearName -Name $Name | Should -BeTrue
    }

    It 'reads a date with no time zone as UTC and treats year 1 as no date' {
        $Unspecified = [datetime]::new(2026, 3, 1, 12, 0, 0, [System.DateTimeKind]::Unspecified)
        (ConvertTo-AIGovUtcDate -Value $Unspecified).Hour | Should -Be 12
        ConvertTo-AIGovUtcDate -Value '0001-01-01T00:00:00Z' | Should -BeNullOrEmpty
        ConvertTo-AIGovUtcDate -Value ([datetime]::MinValue) | Should -BeNullOrEmpty
    }

    It 'does not call a license working when the only Copilot plan in its SKU is disabled' {
        $User = [pscustomobject]@{ assignedLicenses = @([pscustomobject]@{ skuId = 'sku'; disabledPlans = @('planA') }); licenseAssignmentStates = @() }
        Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds 'sku' -CopilotServicePlanIds 'planA', 'planB' -SkuPlanIds @{ sku = @('planA') } | Should -Be 'Turned off'
    }
}

Describe 'Test-AIGovCustomPackage publisher names (issue #100)' {
    It 'uses the given Microsoft publisher names only when type is missing' {
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ publisher = 'Contoso' }) -MicrosoftPublisher 'Contoso' | Should -BeFalse
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ publisher = 'Microsoft' }) -MicrosoftPublisher 'Contoso' | Should -BeTrue
        Test-AIGovCustomPackage -Package ([pscustomobject]@{ type = 'firstParty' }) -MicrosoftPublisher 'Contoso' | Should -BeFalse
    }
}

Describe 'ConvertTo-AIGovMarkdownCell' {
    It 'encodes HTML, escapes the table pipe and collapses line breaks' {
        ConvertTo-AIGovMarkdownCell -Text "<img src=x> & a|b`r`nnext`nlast" | Should -Be '&lt;img src=x&gt; &amp; a&#124;b next last'
    }
    It 'returns an empty string for null and empty text' {
        ConvertTo-AIGovMarkdownCell -Text $null | Should -Be ''
        ConvertTo-AIGovMarkdownCell -Text '' | Should -Be ''
    }
    It 'turns a number into text' {
        ConvertTo-AIGovMarkdownCell -Text 42 | Should -Be '42'
    }
}

Describe 'Test-AIGovApproved' {
    It 'matches exact values and wildcards, without regard to case' {
        Test-AIGovApproved -Value 'User.Read' -Approved 'user.read' | Should -BeTrue
        Test-AIGovApproved -Value 'Mail.Read' -Approved 'User.Read', 'Mail.*' | Should -BeTrue
    }
    It 'does not match another value or part of one' {
        Test-AIGovApproved -Value 'User.ReadWrite' -Approved 'User.Read' | Should -BeFalse
    }
    It 'approves nothing with a null, empty or blank list, even for an empty value' {
        Test-AIGovApproved -Value 'x' -Approved $null | Should -BeFalse
        Test-AIGovApproved -Value 'x' -Approved @() | Should -BeFalse
        Test-AIGovApproved -Value '' -Approved '', '  ' | Should -BeFalse
    }
}

Describe 'Get-AIGovCopilotLicenseState' {
    BeforeAll {
        function Get-State($Licenses, $States) {
            $User = [pscustomobject]@{ assignedLicenses = $Licenses; licenseAssignmentStates = $States }
            Get-AIGovCopilotLicenseState -User $User -CopilotSkuIds 'sku' -CopilotServicePlanIds 'plan'
        }
        function New-License([string]$Sku = 'sku', [string[]]$Disabled = @()) { [pscustomobject]@{ skuId = $Sku; disabledPlans = $Disabled } }
    }
    It 'returns None without a Copilot SKU' {
        Get-State @(New-License 'other') @() | Should -Be 'None'
        Get-State @() @() | Should -Be 'None'
    }
    It 'returns Working when the Copilot plan is on' {
        Get-State @(New-License) @([pscustomobject]@{ skuId = 'sku'; state = 'Active' }) | Should -Be 'Working'
    }
    It 'returns Turned off when the Copilot plan is disabled' {
        Get-State @(New-License -Disabled 'plan') @() | Should -Be 'Turned off'
    }
    It 'returns Error when no assignment of the SKU is active' {
        Get-State @(New-License) @([pscustomobject]@{ skuId = 'sku'; state = 'Error' }) | Should -Be 'Error'
    }
    It 'returns Working when one of two assignments of the SKU is active' {
        Get-State @(New-License) @([pscustomobject]@{ skuId = 'sku'; state = 'Error' }, [pscustomobject]@{ skuId = 'sku'; state = 'ActiveWithError' }) | Should -Be 'Working'
    }
}
