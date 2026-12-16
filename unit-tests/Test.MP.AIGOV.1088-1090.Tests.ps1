BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotLicenseState.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPowerPlatformSkipMessage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotStudioAgent.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovPowerPlatformGet.ps1"
    . "$PSScriptRoot/../pack/helpers/Invoke-AIGovAzureList.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1088.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1089.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1090.ps1"

    # Az.Accounts may not be installed where these tests run, so Mock needs a command to replace.
    if (-not (Get-Command Get-AzAccessToken -ErrorAction SilentlyContinue)) { function Get-AzAccessToken { param($ResourceUrl) } }
    if (-not (Get-Command Get-MtTenantContext -ErrorAction SilentlyContinue)) { function Get-MtTenantContext { param($Service, $Environment) } }

    $script:Plan = '3f30311c-6b1e-48a4-ab79-725b469da960'
    $script:Sku = 'aaaaaaaa-0000-0000-0000-000000000001'

    function New-Sku([int]$Consumed = 2) {
        [pscustomobject]@{ skuId = $script:Sku; skuPartNumber = 'Microsoft_365_Copilot'; consumedUnits = $Consumed; servicePlans = @([pscustomobject]@{ servicePlanId = $script:Plan }) }
    }
    function New-Row([string]$Upn, [string]$Last, [string]$Refresh = ([datetime]::UtcNow.AddDays(-2).ToString('yyyy-MM-dd'))) {
        [pscustomobject]@{ reportRefreshDate = $Refresh; userPrincipalName = $Upn; lastActivityDate = $Last }
    }
    function New-LicensedUser([string]$Upn, [int]$AssignedDaysAgo = 200, [switch]$TurnedOff) {
        $Disabled = if ($TurnedOff) { @($script:Plan) } else { @() }
        [pscustomobject]@{
            id = "id-$Upn"; userPrincipalName = $Upn; accountEnabled = $true
            assignedLicenses = @([pscustomobject]@{ skuId = $script:Sku; disabledPlans = $Disabled })
            licenseAssignmentStates = @([pscustomobject]@{ skuId = $script:Sku; state = 'Active' })
            assignedPlans = @([pscustomobject]@{ servicePlanId = $script:Plan; assignedDateTime = [datetime]::UtcNow.AddDays(-$AssignedDaysAgo).ToString('o'); capabilityStatus = 'Enabled' })
        }
    }
    function Set-Graph1088($Skus, $Rows, $Users) {
        $script:G = @{ Skus = $Skus; Rows = $Rows; Users = $Users }
        Mock Invoke-MtGraphRequest {
            $Uri = [string]$RelativeUri[0]
            switch -Regex ($Uri) {
                '^subscribedSkus$' { $V = $script:G.Skus }
                'getMicrosoft365CopilotUsageUserDetail' { $V = $script:G.Rows }
                '^users$' { $V = $script:G.Users }
                default { throw "Unexpected RelativeUri in test: $Uri" }
            }
            if ($V -is [string] -and $V.StartsWith('throw:')) { throw [System.Exception]::new($V.Substring(6)) }
            $V
        }
    }
    function Day([int]$Ago) { [datetime]::UtcNow.AddDays(-$Ago).ToString('yyyy-MM-dd') }
}

Describe 'Invoke-AIGovPowerPlatformGet' {
    BeforeEach { Mock Get-AzAccessToken { [pscustomobject]@{ Token = 'tok' } } }
    It 'follows @odata.nextLink and returns every item' {
        Mock Invoke-RestMethod -ParameterFilter { $Uri -notmatch 'page2' } { [pscustomobject]@{ value = @(1, 2); '@odata.nextLink' = 'https://api.powerplatform.com/x?page2' } }
        Mock Invoke-RestMethod -ParameterFilter { $Uri -match 'page2' } { [pscustomobject]@{ value = @(3) } }
        $Items = Invoke-AIGovPowerPlatformGet -Path 'licensing/billingPolicies?api-version=2024-10-01'
        $Items.Count | Should -Be 3
        Should -Invoke Invoke-RestMethod -Times 1 -ParameterFilter { $Uri -eq 'https://api.powerplatform.com/licensing/billingPolicies?api-version=2024-10-01' }
    }
    It 'returns a bare array as is' {
        Mock Invoke-RestMethod { , @([pscustomobject]@{ environmentId = 'e1' }, [pscustomobject]@{ environmentId = 'e2' }) }
        (Invoke-AIGovPowerPlatformGet -Path 'licensing/allocationsByEnvironment?api-version=2024-10-01').Count | Should -Be 2
    }
    It 'returns $null for 403 and rethrows other errors' {
        Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 403 (Forbidden).' }
        $null -eq (Invoke-AIGovPowerPlatformGet -Path 'x') | Should -Be $true
        Mock Invoke-RestMethod { throw 'boom' }
        { Invoke-AIGovPowerPlatformGet -Path 'x' } | Should -Throw
    }
    It 'throws on a repeated nextLink' {
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @(1); '@odata.nextLink' = 'https://api.powerplatform.com/same' } }
        { Invoke-AIGovPowerPlatformGet -Path 'x' } | Should -Throw '*repeated nextLink*'
    }
}

Describe 'Test-MPAIGOV1088' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'passes when no Copilot licenses are assigned' {
        Set-Graph1088 -Skus @(New-Sku -Consumed 0) -Rows @() -Users @()
        Test-MPAIGOV1088 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -match 'getMicrosoft365' }
    }
    It 'passes when every seat was used recently' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @((New-Row 'a@x.com' (Day 3)), (New-Row 'b@x.com' (Day 10))) -Users @((New-LicensedUser 'a@x.com'), (New-LicensedUser 'b@x.com'))
        Test-MPAIGOV1088 | Should -Be $true
    }
    It 'fails for a stale seat and a never-used seat, naming them' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @((New-Row 'a@x.com' (Day 60)), (New-Row 'b@x.com' ''), (New-Row 'c@x.com' (Day 1))) `
            -Users @((New-LicensedUser 'a@x.com'), (New-LicensedUser 'b@x.com'), (New-LicensedUser 'c@x.com'))
        Test-MPAIGOV1088 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 of 3' -and $Result -match 'a@x.com' -and $Result -match 'b@x.com' -and $Result -notmatch 'c@x.com' -and $Result -match 'Never'
        }
    }
    It 'leaves out licenses assigned less than UnusedDays ago' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @(New-Row 'new@x.com' '') -Users @(New-LicensedUser 'new@x.com' -AssignedDaysAgo 5)
        Test-MPAIGOV1088 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '1 assigned less than 30 days ago' }
    }
    It 'reports a seat whose Copilot plan is turned off' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @(New-Row 'off@x.com' (Day 1)) -Users @(New-LicensedUser 'off@x.com' -TurnedOff)
        Test-MPAIGOV1088 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'turned off in the license' }
    }
    It 'honors UnusedDays' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @(New-Row 'a@x.com' (Day 45)) -Users @(New-LicensedUser 'a@x.com')
        Test-MPAIGOV1088 -UnusedDays 60 | Should -Be $true
    }
    It 'counts from the report alone when names are concealed' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @((New-Row 'DC8C64D6EC3A3AA17481D7E5EB5B68A6' ''), (New-Row 'E58EEF6A6BBD3D0293CB306D24A42057' (Day 2))) -Users 'throw:should not be called'
        Test-MPAIGOV1088 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 of 2' -and $Result -match 'hides user names' -and $Result -notmatch '\| User \|' }
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -eq 'users' }
    }
    It 'falls back to the report when licensed users cannot be listed' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @(New-Row 'a@x.com' (Day 2)) -Users 'throw:400 Bad Request'
        Test-MPAIGOV1088 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "couldn't be listed" }
    }
    It 'skips as not authorized on a 403 from the report' {
        Set-Graph1088 -Skus @(New-Sku) -Rows 'throw:403 Forbidden' -Users @()
        Test-MPAIGOV1088 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'Reports.Read.All' }
    }
    It 'skips when the report is empty but licenses are assigned' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @() -Users @()
        Test-MPAIGOV1088 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'returned no users' }
    }
    It 'skips when the report is stale' {
        Set-Graph1088 -Skus @(New-Sku) -Rows @(New-Row 'a@x.com' (Day 40) -Refresh (Day 30)) -Users @(New-LicensedUser 'a@x.com')
        Test-MPAIGOV1088 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match "hasn't refreshed" }
    }
    It 'skips with an error when subscribedSkus fails' {
        Set-Graph1088 -Skus 'throw:503' -Rows @() -Users @()
        Test-MPAIGOV1088 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}

Describe 'Test-MPAIGOV1089' {
    BeforeAll {
        function Set-Inventory1089([object[]]$Environments, [object[]]$Agents, [string]$Cloud = 'Commercial') {
            $script:Envs = $Environments
            $script:Bots = $Agents
            $script:Cloud = $Cloud
            Mock Get-MtTenantContext { [pscustomobject]@{ Cloud = $script:Cloud } }
            Mock Invoke-MtAzureResourceGraphRequest {
                if ($Query -match 'powerplatform/environments') { return $script:Envs }
                if ($Query -match 'copilotstudio/agents') { return $script:Bots }
                throw "Unexpected query in test: $Query"
            }
        }
        function New-Env1089([string]$Id) { @{ id = "/e/$Id"; environmentId = $Id; environmentName = "Env $Id"; environmentType = 'Production' } }
        function New-Bot1089([string]$Name, [string]$EnvId) { @{ id = "/a/$Name"; agentId = $Name; displayName = $Name; environmentId = $EnvId } }
        function New-Alloc([string]$EnvId, $Allocated, $Pool) {
            $Rules = @()
            if ($null -ne $Pool) { $Rules += [pscustomobject]@{ ruleType = 'TenantPool'; enabled = $Pool } }
            [pscustomobject]@{ environmentId = $EnvId; currencyAllocations = @([pscustomobject]@{ currencyType = 'MCSMessages'; allocated = $Allocated; enforcementRules = $Rules }) }
        }
    }
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'passes when every environment with agents is capped' {
        Set-Inventory1089 -Environments @((New-Env1089 'e1'), (New-Env1089 'e2')) -Agents @(New-Bot1089 'a' 'e1')
        Mock Invoke-AIGovPowerPlatformGet { , @(New-Alloc 'e1' 5000 $false) }
        Test-MPAIGOV1089 | Should -Be $true
        Should -Invoke Invoke-AIGovPowerPlatformGet -Times 1 -ParameterFilter { $Path -eq 'licensing/allocationsByEnvironment?api-version=2024-10-01' }
    }
    It 'fails for no allocation (draw on by default) and for an allocation with the draw on' {
        Set-Inventory1089 -Environments @((New-Env1089 'e1'), (New-Env1089 'e2'), (New-Env1089 'e3')) -Agents @((New-Bot1089 'a' 'e1'), (New-Bot1089 'b' 'e2'), (New-Bot1089 'c' 'e3'))
        Mock Invoke-AIGovPowerPlatformGet { , @((New-Alloc 'e2' 1000 $true), (New-Alloc 'e3' 1000 $false)) }
        Test-MPAIGOV1089 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2' -and $Result -match 'Env e1' -and $Result -match 'On \(default\)' -and $Result -match 'Env e2' -and $Result -notmatch 'Env e3'
        }
    }
    It 'leaves out approved environments by ID or name' {
        Set-Inventory1089 -Environments @((New-Env1089 'e1'), (New-Env1089 'e2')) -Agents @((New-Bot1089 'a' 'e1'), (New-Bot1089 'b' 'e2'))
        Mock Invoke-AIGovPowerPlatformGet { , @() }
        Test-MPAIGOV1089 -ApprovedEnvironments @('e1', 'Env e*') | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '2 approved' }
    }
    It 'passes when no environment holds agents' {
        Set-Inventory1089 -Environments @(New-Env1089 'e1') -Agents @()
        Mock Invoke-AIGovPowerPlatformGet { throw 'should not be called' }
        Test-MPAIGOV1089 | Should -Be $true
    }
    It 'skips as not authorized when the allocations return 401 or 403' {
        Set-Inventory1089 -Environments @(New-Env1089 'e1') -Agents @(New-Bot1089 'a' 'e1')
        Mock Invoke-AIGovPowerPlatformGet { $null }
        Test-MPAIGOV1089 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
    It 'skips when the inventory is not visible' {
        Set-Inventory1089 -Environments @() -Agents @()
        Test-MPAIGOV1089 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }
    It 'skips as partial in GCC when nothing is found' {
        Set-Inventory1089 -Environments @(New-Env1089 'e1') -Agents @(New-Bot1089 'a' 'e1') -Cloud 'GCC'
        Mock Invoke-AIGovPowerPlatformGet { , @(New-Alloc 'e1' 10 $false) }
        Test-MPAIGOV1089 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' }
    }
}

Describe 'Test-MPAIGOV1090' {
    BeforeAll {
        function New-SpendPolicy([string]$Name, [string]$Billing = 'payAsYouGo', [string]$Sub = 's1', [string]$Rg = 'rg1') {
            [pscustomobject]@{ id = $Name; displayName = $Name; status = 'enabled'; billingMethods = $Billing
                billingInstrument = [pscustomobject]@{ billingSubscriptionId = $Sub; billingResourceGroup = $Rg } }
        }
        function New-Budget([switch]$NoAlert, [switch]$Filtered) {
            $Notify = if ($NoAlert) { [pscustomobject]@{} } else {
                [pscustomobject]@{ actual80 = [pscustomobject]@{ enabled = $true; contactEmails = @('finops@x.com'); contactGroups = @(); contactRoles = @() } }
            }
            $Filter = if ($Filtered) { [pscustomobject]@{ dimensions = 'x' } } else { $null }
            [pscustomobject]@{ name = 'b'; properties = [pscustomobject]@{ amount = 100; notifications = $Notify; filter = $Filter } }
        }
        function Set-Azure1090([hashtable]$Routes) {
            $script:AzureRoutes = $Routes
            Mock Invoke-MtAzureRequest {
                foreach ($Key in $script:AzureRoutes.Keys) {
                    if ($RelativeUri -match $Key) {
                        $Value = $script:AzureRoutes[$Key]
                        if ($Value -eq 'throw') { throw 'boom' }
                        if ($null -eq $Value) { return $null }
                        return [pscustomobject]@{ value = @($Value) }
                    }
                }
                throw "Unexpected RelativeUri in test: $RelativeUri"
            }
        }
    }
    BeforeEach {
        Mock Add-MtTestResultDetail {}
        Mock Invoke-AIGovPowerPlatformGet { , @() }
    }
    It 'passes when the billing resource group has a budget with alerts' {
        Mock Invoke-MtGraphRequest { @(New-SpendPolicy 'P1') }
        Set-Azure1090 @{ 'resourceGroups/rg1/providers/Microsoft.Consumption/budgets' = @(New-Budget); 's1/providers/Microsoft.Consumption/budgets' = @() }
        Test-MPAIGOV1090 | Should -Be $true
    }
    It 'counts an unfiltered subscription budget, not a filtered one' {
        Mock Invoke-MtGraphRequest { @(New-SpendPolicy 'P1') }
        Set-Azure1090 @{ 'resourceGroups/rg1/' = @(); 's1/providers/Microsoft.Consumption/budgets' = @(New-Budget) }
        Test-MPAIGOV1090 | Should -Be $true
        Set-Azure1090 @{ 'resourceGroups/rg1/' = @(); 's1/providers/Microsoft.Consumption/budgets' = @(New-Budget -Filtered) }
        Test-MPAIGOV1090 | Should -Be $false
    }
    It 'fails with no budget, and with a budget that alerts nobody' {
        Mock Invoke-MtGraphRequest { @((New-SpendPolicy 'P1'), (New-SpendPolicy 'P2' -Rg 'rg2'), (New-SpendPolicy 'Prepaid' -Billing 'prepaidCredits' -Rg 'rg3')) }
        Set-Azure1090 @{ 'resourceGroups/rg1/' = @(); 'resourceGroups/rg2/' = @(New-Budget -NoAlert); 's1/providers/Microsoft.Consumption/budgets' = @() }
        Test-MPAIGOV1090 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 of 2' -and $Result -match 'No Azure budget' -and $Result -match 'none sends an alert' -and $Result -notmatch 'rg3'
        }
    }
    It 'includes enabled Power Platform billing policies' {
        Mock Invoke-MtGraphRequest { @() }
        Mock Invoke-AIGovPowerPlatformGet { , @([pscustomobject]@{ name = 'PP plan'; status = 'Enabled'; billingInstrument = [pscustomobject]@{ subscriptionId = 's2'; resourceGroup = 'rgpp' } },
                [pscustomobject]@{ name = 'Off'; status = 'Disabled'; billingInstrument = [pscustomobject]@{ subscriptionId = 's9'; resourceGroup = 'x' } }) }
        Set-Azure1090 @{ 'resourceGroups/rgpp/' = @(); 's2/providers/Microsoft.Consumption/budgets' = @() }
        Test-MPAIGOV1090 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Power Platform billing policy: PP plan' -and $Result -notmatch 's9' }
    }
    It 'passes when there is no pay-as-you-go billing' {
        Mock Invoke-MtGraphRequest { @(New-SpendPolicy 'Prepaid' -Billing 'prepaidCredits') }
        Test-MPAIGOV1090 | Should -Be $true
    }
    It 'skips as partial when budgets cannot be read and nothing else is wrong' {
        Mock Invoke-MtGraphRequest { @(New-SpendPolicy 'P1') }
        Set-Azure1090 @{ 'resourceGroups/rg1/' = $null; 's1/providers/Microsoft.Consumption/budgets' = $null }
        Test-MPAIGOV1090 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'Cost Management Reader' }
    }
    It 'skips as partial when one source cannot be read' {
        Mock Invoke-MtGraphRequest { @(New-SpendPolicy 'P1') }
        Mock Invoke-AIGovPowerPlatformGet { $null }
        Set-Azure1090 @{ 'resourceGroups/rg1/' = @(New-Budget); 's1/providers/Microsoft.Consumption/budgets' = @() }
        Test-MPAIGOV1090 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'Licensing.BillingPolicies.Read' }
    }
    It 'skips as not authorized when neither source can be read' {
        Mock Invoke-MtGraphRequest { throw '403 Forbidden' }
        Mock Invoke-AIGovPowerPlatformGet { $null }
        Test-MPAIGOV1090 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
    It 'lists a pay-as-you-go policy with no billing target as unread' {
        Mock Invoke-MtGraphRequest { @([pscustomobject]@{ id = 'p'; displayName = 'NoTarget'; status = 'enabled'; billingMethods = 'prepaidCredits,payAsYouGo'; billingInstrument = $null }) }
        Test-MPAIGOV1090 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'NoTarget' }
    }
}
