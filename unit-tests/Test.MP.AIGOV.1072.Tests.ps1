BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1072.ps1"

    function Set-ConsentRoute([int[]]$AgeDays = @(), [bool]$Enabled = $true, [int]$Expiry = 30, [object[]]$Extra = @()) {
        $Requests = @(if ($AgeDays.Count -gt 0) { @{ id = 'r1'; appId = 'app1'; appDisplayName = 'Helper bot'; pendingScopes = @(@{ displayName = 'Mail.Read' }) } })
        $Waiting = @($AgeDays | ForEach-Object { @{ status = 'InProgress'; createdDateTime = [datetime]::UtcNow.AddDays(-$_).ToString('o') } })
        Set-AIGovGraphRoute ($Extra + @(
                , @('appConsentRequests$', $Requests, 'InProgress')
                , @('appConsentRequests/r1/userConsentRequests$', $Waiting, 'InProgress')
                , @('^policies/adminConsentRequestPolicy$', @{ isEnabled = $Enabled; requestDurationInDays = $Expiry })
            ))
    }
}

Describe 'Test-MPAIGOV1072' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when the pending request is within the limit' {
        Set-ConsentRoute -AgeDays 3
        Test-MPAIGOV1072 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. No admin consent request has waited more than 14 days \(1 pending\)\.' }
    }

    It 'passes when nothing is pending and the workflow is on' {
        Set-ConsentRoute
        Test-MPAIGOV1072 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '\(0 pending\)' }
    }

    It 'fails and dates a request from its oldest waiting user' {
        Set-ConsentRoute -AgeDays 2, 20
        Test-MPAIGOV1072 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Helper bot \| app1 \| \d{4}-\d{2}-\d{2} \| 20 \| 2 \| Mail\.Read'
        }
    }

    It 'passes the declared Low severity on a finding' {
        Set-ConsentRoute -AgeDays 20
        Test-MPAIGOV1072 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' }
    }

    It 'still fails when the user requests of another app cannot be read, and names it' {
        Set-ConsentRoute -AgeDays 20 -Extra @(
            , @('appConsentRequests$', @(
                    @{ id = 'r1'; appId = 'app1'; appDisplayName = 'Helper bot'; pendingScopes = @() }
                    @{ id = 'r2'; appId = 'app2'; appDisplayName = 'Second app'; pendingScopes = @() }
                ), 'InProgress')
            , @('appConsentRequests/r2/userConsentRequests$', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1072 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -cmatch '^Found 1 admin consent request\(s\) waiting more than 14 days' -and $Result -cmatch "Couldn't read: user requests for Second app\. These aren't reflected in this result\.$"
        }
    }

    It 'skips as partial when a waiting request has no date' {
        Set-ConsentRoute -AgeDays 3 -Extra @(, @('appConsentRequests/r1/userConsentRequests$', @(@{ status = 'InProgress'; createdDateTime = $null }), 'InProgress'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*a request date for Helper bot\.$' }
    }

    It 'skips as partial when the admin consent request policy cannot be read' {
        Set-ConsentRoute -AgeDays 3 -Extra @(, @('adminConsentRequestPolicy', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*the admin consent request policy\.$' }
    }

    It 'skips with an error when requests fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'honors a longer limit' {
        Set-ConsentRoute -AgeDays 20
        Test-MPAIGOV1072 -MaxPendingRequestDays 25 | Should -Be $true
    }

    It 'skips NotAuthorized when requests cannot be read' {
        Set-AIGovGraphRoute @(, @('.', 'throw:403 Forbidden'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'ConsentRequest\.Read\.All' }
    }

    It 'skips when the workflow is off and nothing is pending' {
        Set-ConsentRoute -Enabled $false
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^The admin consent workflow is off' }
    }

    It 'skips when requests expire before they could be overdue' {
        Set-ConsentRoute -AgeDays 3 -Expiry 7
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Requests expire after 7 day\(s\)' }
    }

    It 'skips as partial, not pass, when user requests cannot be read' {
        Set-ConsentRoute -AgeDays 3 -Extra @(, @('userConsentRequests$', 'throw:500 boom'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match '^Partial check.*Helper bot' }
    }
}
