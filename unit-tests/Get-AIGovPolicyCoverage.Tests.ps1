BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPolicyCoverage.ps1"

    $script:Wanted = '85455646-5d02-433e-a42d-265151140427'
    $script:Other = 'b6ca2367-8597-4a3f-ab19-48f58d6d9278'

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

    function New-Account([string]$Name, [string]$Sub = 's1') {
        @{ id = "/subscriptions/$Sub/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/$Name"; name = $Name; subscriptionId = $Sub; resourceGroup = 'rg'; kind = 'AIServices' }
    }

    # An assignment of a built-in policy. Overrides go in -Property (properties.* keys).
    function New-Assignment([string]$Name, [string]$DefinitionGuid, [hashtable]$Property = @{}) {
        $Properties = @{
            displayName        = $Name
            policyDefinitionId = "/providers/Microsoft.Authorization/policyDefinitions/$DefinitionGuid"
            scope              = '/subscriptions/s1'
            enforcementMode    = 'Default'
            notScopes          = @()
        }
        foreach ($Key in $Property.Keys) { $Properties[$Key] = $Property[$Key] }
        @{ name = $Name; properties = $Properties }
    }
}

Describe 'Get-AIGovPolicyCoverage' {
    It 'reads the assignments of each subscription once, with api-version 2023-04-01' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @() } }
        $Rows = @(Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1' 's1'), (New-Account 'a2' 's1'), (New-Account 'a3' 's2')))
        $Rows.Count | Should -Be 2
        Should -Invoke Invoke-MtAzureRequest -Times 2 -Exactly -ParameterFilter { $RelativeUri -match '^/subscriptions/s[12]/providers/Microsoft.Authorization/policyAssignments$' -and $ApiVersion -eq '2023-04-01' }
        ($Rows | Where-Object Subscription -EQ 's1').Accounts | Should -Be @('a1', 'a2')
    }

    It 'covers a subscription with a direct assignment and shows its effect' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Agent kinds' $Wanted @{ parameters = @{ effect = @{ value = 'Deny' } } })) } }
        $Row = Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))
        $Row.Covered | Should -Be $true
        $Row.Assignments | Should -Be 'Agent kinds (Deny)'
        $Row.ReadError | Should -BeNullOrEmpty
    }

    It 'accepts an assignment inherited from a management group' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'From MG' $Wanted @{ scope = '/providers/Microsoft.Management/managementGroups/mg1' })) } }
        (Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))).Covered | Should -Be $true
    }

    It 'matches any of several definitions' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Denied kinds' $Other)) } }
        (Get-AIGovPolicyCoverage -DefinitionId @($Wanted, $Other) -Account @((New-Account 'a1'))).Covered | Should -Be $true
    }

    It 'does not count DoNotEnforce, a Disabled effect, an exclusion, a resource group scope or another policy' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @(
                    (New-Assignment 'Not enforced' $Wanted @{ enforcementMode = 'DoNotEnforce' })
                    (New-Assignment 'Disabled' $Wanted @{ parameters = @{ effect = @{ value = 'Disabled' } } })
                    (New-Assignment 'Excluded' $Wanted @{ notScopes = @('/subscriptions/s1') })
                    (New-Assignment 'One group' $Wanted @{ scope = '/subscriptions/s1/resourceGroups/rg1' })
                    (New-Assignment 'Other policy' '00000000-0000-0000-0000-000000000000')
                ) } }
        $Row = Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))
        $Row.Covered | Should -Be $false
        $Row.ReadError | Should -BeNullOrEmpty
    }

    It 'finds the definition inside an initiative, and reads each initiative once' {
        $SetId = '/providers/Microsoft.Authorization/policySetDefinitions/set1'
        $Assignment = @{ name = 'Initiative'; properties = @{ displayName = 'Foundry initiative'; policyDefinitionId = $SetId; scope = '/subscriptions/s1'; enforcementMode = 'Default'; notScopes = @() } }
        Set-AzureRoute @{
            '/policyAssignments$'    = @{ value = @($Assignment) }
            '/policySetDefinitions/' = @{ properties = @{ policyDefinitions = @(@{ policyDefinitionId = "/providers/Microsoft.Authorization/policyDefinitions/$Wanted" }) } }
        }
        $Rows = @(Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1' 's1'), (New-Account 'a2' 's2')))
        $Rows.Covered | Should -Be @($true, $true)
        $Rows[0].Assignments | Should -Match 'Foundry initiative \(default effect, in an initiative\)'
        Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter { $RelativeUri -match 'policySetDefinitions/set1$' }
    }

    It 'does not count an initiative that lacks the definition' {
        $Assignment = @{ name = 'Initiative'; properties = @{ policyDefinitionId = '/providers/Microsoft.Authorization/policySetDefinitions/set1'; scope = '/subscriptions/s1'; enforcementMode = 'Default'; notScopes = @() } }
        Set-AzureRoute @{
            '/policyAssignments$'    = @{ value = @($Assignment) }
            '/policySetDefinitions/' = @{ properties = @{ policyDefinitions = @(@{ policyDefinitionId = "/providers/Microsoft.Authorization/policyDefinitions/$Other" }) } }
        }
        $Row = Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))
        $Row.Covered | Should -Be $false
        $Row.ReadError | Should -BeNullOrEmpty
    }

    It 'reports a read error when an initiative can''t be read and nothing else covers the subscription' {
        $Assignment = @{ name = 'Initiative'; properties = @{ policyDefinitionId = '/providers/Microsoft.Authorization/policySetDefinitions/set1'; scope = '/subscriptions/s1'; enforcementMode = 'Default'; notScopes = @() } }
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @($Assignment) }; '/policySetDefinitions/' = 'throw' }
        $Row = Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))
        $Row.Covered | Should -Be $false
        $Row.ReadError | Should -Match "couldn't read initiative.*set1"
    }

    It 'does not count an assignment whose override disables the effect (issue #132)' {
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Off' $Wanted @{ overrides = @(@{ kind = 'policyEffect'; value = 'disabled' }) })) } }
        $Row = Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))
        $Row.Covered | Should -Be $false
        $Row.ReadError | Should -BeNullOrEmpty
    }

    It 'honours an override by reference id inside an initiative' {
        $Set = @{ properties = @{ policyDefinitions = @(@{ policyDefinitionId = "/providers/Microsoft.Authorization/policyDefinitions/$Wanted"; policyDefinitionReferenceId = 'kinds' }) } }
        $Assignment = @{ name = 'Initiative'; properties = @{ policyDefinitionId = '/providers/Microsoft.Authorization/policySetDefinitions/set1'; scope = '/subscriptions/s1'; enforcementMode = 'Default'
                overrides = @(@{ kind = 'policyEffect'; value = 'disabled'; selectors = @(@{ kind = 'policyDefinitionReferenceId'; in = @('kinds') }) }) } }
        Set-AzureRoute @{ '/policyAssignments$' = @{ value = @($Assignment) }; '/policySetDefinitions/' = $Set }
        (Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))).Covered | Should -Be $false
        $Assignment.properties.overrides[0].selectors[0].in = @('something-else')
        (Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))).Covered | Should -Be $true
    }

    It 'reports unknown for resource selectors or a location override' {
        foreach ($Limit in @(
                @{ resourceSelectors = @(@{ name = 'east'; selectors = @(@{ kind = 'resourceLocation'; in = @('eastus') }) }) }
                @{ overrides = @(@{ kind = 'policyEffect'; value = 'disabled'; selectors = @(@{ kind = 'resourceLocation'; in = @('eastus') }) }) }
            )) {
            Set-AzureRoute @{ '/policyAssignments$' = @{ value = @((New-Assignment 'Partly' $Wanted $Limit)) } }
            $Row = Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))
            $Row.Covered | Should -Be $false
            $Row.ReadError | Should -Match 'limited by resource selectors.*Partly'
        }
    }

    It 'reports no access when Azure answers 401 or 403' {
        Set-AzureRoute @{ '/policyAssignments$' = $null }
        (Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))).ReadError | Should -Be 'no access'
    }

    It 'reports the error text when the call fails' {
        Set-AzureRoute @{ '/policyAssignments$' = 'throw' }
        (Get-AIGovPolicyCoverage -DefinitionId $Wanted -Account @((New-Account 'a1'))).ReadError | Should -Be 'boom'
    }
}
