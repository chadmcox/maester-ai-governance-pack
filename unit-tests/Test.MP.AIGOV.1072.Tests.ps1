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
    }

    It 'fails and dates a request from its oldest waiting user' {
        Set-ConsentRoute -AgeDays 2, 20
        Test-MPAIGOV1072 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Helper bot \| app1 \| \d{4}-\d{2}-\d{2} \| 20 \| 2 \| Mail\.Read'
        }
    }

    It 'honors a longer limit' {
        Set-ConsentRoute -AgeDays 20
        Test-MPAIGOV1072 -MaxPendingRequestDays 25 | Should -Be $true
    }

    It 'skips NotAuthorized when requests cannot be read' {
        Set-AIGovGraphRoute @(, @('.', 'throw:403 Forbidden'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips when the workflow is off and nothing is pending' {
        Set-ConsentRoute -Enabled $false
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'workflow is off' }
    }

    It 'skips when requests expire before they could be overdue' {
        Set-ConsentRoute -AgeDays 3 -Expiry 7
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match 'expire after 7 day' }
    }

    It 'skips as partial, not pass, when user requests cannot be read' {
        Set-ConsentRoute -AgeDays 3 -Extra @(, @('userConsentRequests$', 'throw:500 boom'))
        Test-MPAIGOV1072 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedCustomReason -match '^Partial check.*Helper bot' }
    }
}
