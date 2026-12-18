BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovAzureAiAccount.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovAccountRaiPolicy.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPolicyCoverage.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1082.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1083.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1084.ps1"

    $script:AcsBaseline = '9edf9b13-68ea-4cf8-8ac4-4e29ff113bdf'
    $script:AllowedKinds = '85455646-5d02-433e-a42d-265151140427'

    # Mocks Invoke-MtAzureRequest from a hashtable of '<regex on RelativeUri>' = <value>.
    # A value of 'throw' throws; $null means 401/403 (Invoke-MtAzureRequest returns $null).
    function Set-AzureRoute([hashtable]$Routes) {
        $script:AzureRoutes = $Routes
        Mock Invoke-MtAzureRequest {
            foreach ($Key in $script:AzureRoutes.Keys) {
                if ($RelativeUri -match $Key) {
                    $Value = $script:AzureRoutes[$Key]
                    if ($Value -eq 'throw') { throw 'boom' }
                    return $Value
                }
            }
            throw "Unexpected RelativeUri in test: $RelativeUri"
        }
    }

    function New-Account([string]$Name, [string]$Sub = 's1', [string]$Kind = 'AIServices') {
        @{ id = "/subscriptions/$Sub/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/$Name"; name = $Name; subscriptionId = $Sub; resourceGroup = 'rg'; kind = $Kind }
    }
    # An ACS guardrail whose manifest binds the named intervention points.
    function New-AcsPolicy([string]$Name, [string[]]$Points) {
        $Bindings = @{}
        foreach ($Point in $Points) { $Bindings[$Point] = @{ policy = @{ name = 'p' }; policy_target = '$snap.input'; policy_target_kind = 'user_input' } }
        @{ name = $Name; properties = @{ format = 'ACS'; acs = @{ agent_control_specification_version = '1'; intervention_points = $Bindings } } }
    }
    function New-FilterPolicy([string]$Name) {
        @{ name = $Name; properties = @{ mode = 'Blocking'; contentFilters = @(@{ name = 'Jailbreak'; enabled = $true; blocking = $true; source = 'Prompt' }) } }
    }
    function New-Assignment([string]$Name, [string]$DefinitionGuid) {
        @{ name = $Name; properties = @{ displayName = $Name; policyDefinitionId = "/providers/Microsoft.Authorization/policyDefinitions/$DefinitionGuid"; scope = '/subscriptions/s1'; enforcementMode = 'Default'; notScopes = @() } }
    }
}

Describe 'Test-MPAIGOV1082' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1')) }
    }

    It 'skips, not passes, when no AI account is visible' {
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Test-MPAIGOV1082 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'account is visible' }
    }

    It 'reads RAI policies with api-version 2026-11-15-preview' {
        Mock Invoke-MtAzureRequest { @{ value = @() } }
        Test-MPAIGOV1082 | Should -Be $true
        Should -Invoke Invoke-MtAzureRequest -Times 1 -ParameterFilter { $RelativeUri -match '/raiPolicies$' -and $ApiVersion -eq '2026-11-15-preview' }
    }

    It 'passes when no guardrail is in ACS format, and counts the others' {
        Set-AzureRoute @{ '/raiPolicies$' = @{ value = @((New-FilterPolicy 'Filter1')) } }
        Test-MPAIGOV1082 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No RAI policy in 1 AI account.* is in ACS format' -and $Result -match '1 RAI policy or policies are content-filter' }
    }

    It 'passes an ACS guardrail that binds both tool intervention points' {
        Set-AzureRoute @{ '/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('input', 'pre_tool_call', 'post_tool_call', 'output'))) } }
        Test-MPAIGOV1082 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. All 1 ACS guardrail' }
    }

    It 'fails Medium for a guardrail with no tool call binding, no tool result binding, or neither' {
        Set-AzureRoute @{ '/raiPolicies$' = @{ value = @(
                    (New-AcsPolicy 'NoCall' @('input', 'post_tool_call'))
                    (New-AcsPolicy 'NoResult' @('pre_tool_call'))
                    (New-AcsPolicy 'InputOnly' @('input', 'output'))
                    (New-AcsPolicy 'Complete' @('pre_tool_call', 'post_tool_call'))
                ) } }
        Test-MPAIGOV1082 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 3 of 4' -and $Result -match 'NoCall' -and $Result -match 'NoResult' -and $Result -match 'InputOnly' -and $Result -notmatch 'Complete'
        }
    }

    It 'fails an ACS guardrail whose manifest wasn''t returned' {
        Set-AzureRoute @{ '/raiPolicies$' = @{ value = @(@{ name = 'Bare'; properties = @{ format = 'ACS' } }) } }
        Test-MPAIGOV1082 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "manifest wasn(&#39;|')t returned" }
    }

    It 'notes accounts it could not read and still checks the rest' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1'), (New-Account 'a2')) }
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-AcsPolicy 'InputOnly' @('input'))) }
            'accounts/a2/raiPolicies$' = $null
        }
        Test-MPAIGOV1082 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 of 1' -and $Result -match "Couldn't read the RAI policies of 1 account\(s\): a2" }
    }

    It 'skips when no account can be read' {
        Set-AzureRoute @{ '/raiPolicies$' = 'throw' }
        Test-MPAIGOV1082 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read the RAI policies of any of the 1 AI account" -and $SkippedCustomReason -match '2026-11-15-preview' }
    }

    It 'skips as partial when the readable guardrails are complete but another account could not be read' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1'), (New-Account 'a2')) }
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-AcsPolicy 'Complete' @('pre_tool_call', 'post_tool_call'))) }
            'accounts/a2/raiPolicies$' = $null
        }
        Test-MPAIGOV1082 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' -and $SkippedCustomReason -cmatch "Couldn't read the RAI policies of 1 account\(s\): a2"
        }
    }

    It 'skips when Resource Graph fails' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        Test-MPAIGOV1082 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't query Azure Resource Graph for AI accounts" }
    }
}

Describe 'Test-MPAIGOV1083' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'a2' 's2')) }
    }

    It 'skips, not passes, when no AI account is visible' {
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'account is visible' }
    }

    It 'passes without reading policy assignments when no guardrail is in ACS format' {
        Set-AzureRoute @{ '/raiPolicies$' = @{ value = @((New-FilterPolicy 'Filter1')) } }
        Test-MPAIGOV1083 | Should -Be $true
        Should -Invoke Invoke-MtAzureRequest -Times 0 -ParameterFilter { $RelativeUri -match 'policyAssignments' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'no baseline to enforce' }
    }

    It 'checks only subscriptions that hold an ACS guardrail, and passes when the baseline policy is assigned' {
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('pre_tool_call'))) }
            'accounts/a2/raiPolicies$' = @{ value = @((New-FilterPolicy 'Filter1')) }
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @((New-Assignment 'ACS baseline' $AcsBaseline)) }
        }
        Test-MPAIGOV1083 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. All 1 account' }
    }

    It 'fails Low for a subscription with an ACS guardrail and no baseline policy' {
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('pre_tool_call'))) }
            'accounts/a2/raiPolicies$' = @{ value = @() }
            '/policyAssignments$'      = @{ value = @((New-Assignment 'Something else' '00000000-0000-0000-0000-000000000000')) }
        }
        Test-MPAIGOV1083 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Found 1 of 1' -and $Result -match 's1' -and $Result -match 'a1' }
    }

    It 'skips as partial when no ACS guardrail is found but an account could not be read (issue #111)' {
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-FilterPolicy 'Filter1')) }
            'accounts/a2/raiPolicies$' = $null
        }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: no ACS guardrail was found' -and $SkippedCustomReason -cmatch 'a2' }
    }

    It 'skips as partial when the ACS accounts are covered but another account could not be read' {
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('pre_tool_call'))) }
            'accounts/a2/raiPolicies$' = $null
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @((New-Assignment 'ACS baseline' $AcsBaseline)) }
        }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: nothing was found in what could be read' -and $SkippedCustomReason -cmatch "Couldn't read the RAI policies of 1 account\(s\): a2"
        }
    }

    It 'skips as partial when the policy assignments of one ACS account cannot be read and the other is covered' {
        Set-AzureRoute @{
            '/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('pre_tool_call'))) }
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @((New-Assignment 'ACS baseline' $AcsBaseline)) }
            '/subscriptions/s2/providers/Microsoft.Authorization/policyAssignments$' = $null
        }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: nothing was found' -and $SkippedCustomReason -cmatch "Couldn't evaluate the Azure Policy assignments of 1 account\(s\): a2 \(no access\)"
        }
    }

    It 'still fails Low when the policy assignments of another ACS account cannot be read, and names it' {
        Set-AzureRoute @{
            '/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('pre_tool_call'))) }
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @() }
            '/subscriptions/s2/providers/Microsoft.Authorization/policyAssignments$' = $null
        }
        Test-MPAIGOV1083 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -cmatch '^Found 1 of 1 account\(s\)' -and $Result -cmatch "Couldn't evaluate the Azure Policy assignments of 1 account\(s\): a2 \(no access\)"
        }
    }

    It 'skips when Resource Graph fails' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't query Azure Resource Graph for AI accounts" }
    }

    It 'skips when the policy assignments can''t be read' {
        Set-AzureRoute @{
            'accounts/a1/raiPolicies$' = @{ value = @((New-AcsPolicy 'Acs1' @('pre_tool_call'))) }
            'accounts/a2/raiPolicies$' = @{ value = @() }
            '/policyAssignments$'      = $null
        }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't evaluate the Azure Policy assignments for any of the 1 account\(s\) with ACS guardrails \(no access\)" }
    }

    It 'skips when no RAI policy can be read' {
        Set-AzureRoute @{ '/raiPolicies$' = 'throw' }
        Test-MPAIGOV1083 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't read the RAI policies of any of the 2 AI account" -and $SkippedCustomReason -match '2026-11-15-preview' }
    }
}

Describe 'Test-MPAIGOV1084' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'oai1' 's2' 'OpenAI')) }
    }

    It 'passes when there are no Foundry accounts, ignoring plain Azure OpenAI accounts' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'oai1' 's2' 'OpenAI')) }
        Test-MPAIGOV1084 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'No Microsoft Foundry (Azure AI Services) accounts were found in the subscriptions Maester can read.' }
    }
    It 'skips, not passes, when no AI account is visible' {
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Test-MPAIGOV1084 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'account is visible' }
    }

    It 'passes when an agent kinds or tools policy is assigned' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Allowed kinds' $AllowedKinds)) } }
        Test-MPAIGOV1084 | Should -Be $true
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter { $RelativeUri -match '/subscriptions/s1/' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. All 1 Foundry account' }
    }

    It 'fails Low for an empty denied agent kinds list (issue #51)' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Denied kinds' 'b6ca2367-8597-4a3f-ab19-48f58d6d9278')) } }
        Test-MPAIGOV1084 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -cmatch '^Found 1 of 1 Foundry account' }
    }

    It 'skips as partial when one Foundry account is covered and another cannot be evaluated' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'a3' 's3')) }
        Set-AzureRoute @{
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @((New-Assignment 'Allowed kinds' $AllowedKinds)) }
            '/subscriptions/s3/providers/Microsoft.Authorization/policyAssignments$' = $null
        }
        Test-MPAIGOV1084 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' -and $SkippedCustomReason -cmatch "Couldn't evaluate the Azure Policy assignments of 1 account\(s\): a3 \(no access\)"
        }
    }

    It 'still fails Low when another Foundry account cannot be evaluated, and names it' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'a3' 's3')) }
        Set-AzureRoute @{
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @() }
            '/subscriptions/s3/providers/Microsoft.Authorization/policyAssignments$' = $null
        }
        Test-MPAIGOV1084 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -cmatch '^Found 1 of 1 Foundry account' -and $Result -cmatch "Couldn't evaluate the Azure Policy assignments of 1 account\(s\): a3 \(no access\)"
        }
    }

    It 'fails Low when none is assigned' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @() } }
        Test-MPAIGOV1084 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Found 1 of 1' -and $Result -match 'a1' -and $Result -notmatch 'oai1' }
    }

    It 'skips when the only assignment is limited by resource selectors (issue #132)' {
        $Limited = New-Assignment 'Kinds east' $AllowedKinds
        $Limited.properties.resourceSelectors = @(@{ name = 'e'; selectors = @(@{ kind = 'resourceLocation'; in = @('eastus') }) })
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @($Limited) } }
        Test-MPAIGOV1084 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't evaluate the Azure Policy assignments for any of the 1 Foundry account" -and $SkippedCustomReason -match 'resource selectors' }
    }

    It 'skips when the policy assignments can''t be read' {
        Set-AzureRoute @{ '/policyAssignments$' = 'throw' }
        Test-MPAIGOV1084 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't evaluate the Azure Policy assignments for any of the 1 Foundry account\(s\) \(boom\)" }
    }

    It 'skips when Resource Graph fails' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        Test-MPAIGOV1084 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Couldn't query Azure Resource Graph for AI accounts" }
    }
}
