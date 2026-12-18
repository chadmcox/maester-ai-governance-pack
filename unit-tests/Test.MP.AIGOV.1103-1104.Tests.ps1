# Dev-only Pester unit tests for Test-MPAIGOV1103 and Test-MPAIGOV1104. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovAzureAiAccount.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPolicyCoverage.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1103.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1104.ps1"

    $script:AllowedImages = 'd0d9ac6c-628b-46c1-a177-eb22b12ce588'
    $script:DeniedImages = '215c2c77-3afb-4f55-be2f-709b60dc8d53'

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
    function New-Project([string]$Name, $ToolControls) {
        $Properties = @{ provisioningState = 'Succeeded' }
        if ($null -ne $ToolControls) { $Properties.toolControls = $ToolControls }
        @{ name = $Name; properties = $Properties }
    }
    function New-Assignment([string]$Name, [string]$DefinitionGuid) {
        @{ name = $Name; properties = @{ displayName = $Name; policyDefinitionId = "/providers/Microsoft.Authorization/policyDefinitions/$DefinitionGuid"; scope = '/subscriptions/s1'; enforcementMode = 'Default'; notScopes = @() } }
    }
}

Describe 'Test-MPAIGOV1103' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'oai1' 's2' 'OpenAI')) }
    }

    It 'reads the projects of Foundry accounts only, with api-version 2026-11-15-preview' {
        Set-AzureRoute @{ '/accounts/a1/projects$' = @{ value = @((New-Project 'a1/p1' @{ defaultAction = 'Deny'; allowedTools = @(@{ type = 'file_search' }) })) } }
        Test-MPAIGOV1103 | Should -Be $true
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter { $RelativeUri -match '/accounts/a1/projects$' -and $ApiVersion -eq '2026-11-15-preview' }
        Should -Invoke Invoke-MtAzureRequest -Times 0 -ParameterFilter { $RelativeUri -match 'oai1' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. All 1 Foundry project' }
    }

    It 'fails Low for no tool controls, a default action other than Deny, and an MCP entry for every host' {
        Set-AzureRoute @{ '/accounts/a1/projects$' = @{ value = @(
                    (New-Project 'a1/open' $null)
                    (New-Project 'a1/allow' @{ defaultAction = 'Allow' })
                    (New-Project 'a1/nodefault' @{ allowedTools = @() })
                    (New-Project 'a1/anymcp' @{ defaultAction = 'Deny'; allowedTools = @(@{ type = 'mcp'; serverUrl = 'https://*' }, @{ type = 'mcp'; serverUrl = 'https://mcp.contoso.com/*' }) })
                    (New-Project 'a1/good' @{ defaultAction = 'Deny'; allowedTools = @(@{ type = 'mcp'; serverUrl = 'https://*.contoso.com/mcp' }) })
                ) } }
        Test-MPAIGOV1103 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 4 of 5' -and
            $Result -match 'open \| \(no tool controls\) \| 0 \| no tool controls, so any tool can run' -and
            $Result -match 'allow \| Allow \| 0 \| default action is Allow' -and
            $Result -match 'nodefault \| \(none\) \| 0 \| tool controls have no default action' -and
            $Result -match 'anymcp \| Deny \| 2 \| allows every MCP server: https://\\\*' -and
            $Result -notmatch '\| good \|'
        }
    }

    It 'passes when the Foundry accounts have no project' {
        Set-AzureRoute @{ '/accounts/a1/projects$' = @{ value = @() } }
        Test-MPAIGOV1103 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No project was found' }
    }

    It 'passes when there are no Foundry accounts, ignoring plain Azure OpenAI accounts' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'oai1' 's2' 'OpenAI')) }
        Test-MPAIGOV1103 | Should -Be $true
    }

    It 'skips, not passes, when no AI account is visible' {
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Test-MPAIGOV1103 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'account is visible' }
    }

    It 'skips when Resource Graph fails' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        Test-MPAIGOV1103 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Resource Graph' }
    }

    It 'skips when no account''s projects can be read (<Name>)' -ForEach @(
        @{ Name = 'no access'; Value = $null; Reason = 'no access' }
        @{ Name = 'error'; Value = 'throw'; Reason = 'boom' }
    ) {
        Set-AzureRoute @{ '/accounts/a1/projects$' = $Value }
        Test-MPAIGOV1103 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match "any of the 1" -and $SkippedCustomReason -match $Reason }
    }

    It 'skips as partial when one account is clean and another can''t be read' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'a2' 's1')) }
        Set-AzureRoute @{
            '/accounts/a1/projects$' = @{ value = @((New-Project 'p1' @{ defaultAction = 'Deny' })) }
            '/accounts/a2/projects$' = $null
        }
        Test-MPAIGOV1103 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'a2 \(no access\)' }
    }

    It 'still fails when another account can''t be read' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'a2' 's1')) }
        Set-AzureRoute @{
            '/accounts/a1/projects$' = @{ value = @((New-Project 'p1' $null)) }
            '/accounts/a2/projects$' = 'throw'
        }
        Test-MPAIGOV1103 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Found 1 of 1' -and $Result -match "Couldn't read the projects of 1 account" }
    }
}

Describe 'Test-MPAIGOV1104' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'oai1' 's2' 'OpenAI')) }
    }

    It 'passes when the allowed container images policy is assigned, even with an empty list' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Approved images' $AllowedImages)) } }
        Test-MPAIGOV1104 | Should -Be $true
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter { $RelativeUri -match '/subscriptions/s1/' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. All 1 Foundry account' }
    }

    It 'fails Low when only the denied container images policy is assigned' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Denied images' $DeniedImages)) } }
        Test-MPAIGOV1104 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'Found 1 of 1' -and $Result -match 'a1' -and $Result -notmatch 'oai1' }
    }

    It 'fails Low when the assignment is not enforced' {
        $Assignment = New-Assignment 'Approved images' $AllowedImages
        $Assignment.properties.enforcementMode = 'DoNotEnforce'
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @($Assignment) } }
        Test-MPAIGOV1104 | Should -Be $false
    }

    It 'passes when there are no Foundry accounts, ignoring plain Azure OpenAI accounts' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'oai1' 's2' 'OpenAI')) }
        Test-MPAIGOV1104 | Should -Be $true
    }

    It 'skips, not passes, when no AI account is visible' {
        Mock Invoke-MtAzureResourceGraphRequest { @() }
        Test-MPAIGOV1104 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'account is visible' }
    }

    It 'skips when the policy assignments can''t be read' {
        Set-AzureRoute @{ '/policyAssignments$' = 'throw' }
        Test-MPAIGOV1104 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match "Couldn't evaluate" }
    }

    It 'skips as partial when one subscription is covered and another can''t be read' {
        Mock Invoke-MtAzureResourceGraphRequest { @((New-Account 'a1' 's1'), (New-Account 'a2' 's2')) }
        Set-AzureRoute @{
            '/subscriptions/s1/providers/Microsoft.Authorization/policyAssignments$' = @{ value = @((New-Assignment 'Approved images' $AllowedImages)) }
            '/subscriptions/s2/providers/Microsoft.Authorization/policyAssignments$' = $null
        }
        Test-MPAIGOV1104 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'a2 \(no access\)' }
    }

    It 'skips when Resource Graph fails' {
        Mock Invoke-MtAzureResourceGraphRequest { throw 'not connected' }
        Test-MPAIGOV1104 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Resource Graph' }
    }
}
