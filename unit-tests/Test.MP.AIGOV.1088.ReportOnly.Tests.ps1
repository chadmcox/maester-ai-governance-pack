# Regression tests for issue #159: when the usage report can't be matched to current licenses (names hidden, or
# the licensed users can't be listed), historical report rows must not be counted as current unused seats.
BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCopilotLicenseState.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1088.ps1"

    $script:RPlan = '3f30311c-6b1e-48a4-ab79-725b469da960'
    function New-RSku([int]$Consumed) {
        [pscustomobject]@{ skuId = 'aaaaaaaa-0000-0000-0000-000000000001'; skuPartNumber = 'Microsoft_365_Copilot'; consumedUnits = $Consumed; servicePlans = @([pscustomobject]@{ servicePlanId = $script:RPlan }) }
    }
    function New-RRow([string]$Upn, [string]$Last) {
        [pscustomobject]@{ reportRefreshDate = [datetime]::UtcNow.AddDays(-2).ToString('yyyy-MM-dd'); userPrincipalName = $Upn; lastActivityDate = $Last }
    }
    function RDay([int]$Ago) { [datetime]::UtcNow.AddDays(-$Ago).ToString('yyyy-MM-dd') }
    # Concealed report names are 32-character hex strings with no '@'.
    function New-RHidden([int]$Index, [string]$Last) { New-RRow ('{0:X32}' -f $Index) $Last }
    function Set-RGraph($Skus, $Rows, $Users) {
        $script:RG = @{ Skus = $Skus; Rows = $Rows; Users = $Users }
        Mock Invoke-MtGraphRequest {
            $Uri = [string]$RelativeUri[0]
            switch -Regex ($Uri) {
                '^subscribedSkus$' { $V = $script:RG.Skus }
                'getMicrosoft365CopilotUsageUserDetail' { $V = $script:RG.Rows }
                '^users$' { $V = $script:RG.Users }
                default { throw "Unexpected RelativeUri in test: $Uri" }
            }
            if ($V -is [string] -and $V.StartsWith('throw:')) { throw [System.Exception]::new($V.Substring(6)) }
            $V
        }
    }
}

Describe 'Test-MPAIGOV1088 report-only counting (issue #159)' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'never reports more unused seats than are assigned (51 historical rows, 50 seats)' {
        Set-RGraph -Skus @(New-RSku 50) -Rows @(1..51 | ForEach-Object { New-RHidden $_ '' }) -Users 'throw:should not be called'
        Test-MPAIGOV1088 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 50 of 50 assigned Copilot seat\(s\) \(100%\)' -and $Result -notmatch '51 of' -and
            $Result -match '51 report row\(s\) read' -and $Result -match '1 more row\(s\) than assigned licenses' -and $Result -match 'hidden'
        }
    }
    It 'gives a range, not an exact percentage, when the bounds differ' {
        # 3 seats; 4 rows: 1 active, 3 unused. At least 2 of the 3 seats are unused, and at most 3.
        $Rows = @((New-RHidden 1 (RDay 2)), (New-RHidden 2 ''), (New-RHidden 3 ''), (New-RHidden 4 (RDay 80)))
        Set-RGraph -Skus @(New-RSku 3) -Rows $Rows -Users @()
        Test-MPAIGOV1088 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Found at least 2 and up to 3 of 3 assigned Copilot seat\(s\)' -and $Result -notmatch '\d+%'
        }
    }
    It 'skips as partial when every unused row could belong to a removed license' {
        # 2 seats; 3 rows: 2 active, 1 unused. The unused row may be a user whose license was removed.
        $Rows = @((New-RHidden 1 (RDay 1)), (New-RHidden 2 (RDay 3)), (New-RHidden 3 ''))
        Set-RGraph -Skus @(New-RSku 2) -Rows $Rows -Users @()
        Test-MPAIGOV1088 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'no longer hold a Copilot license'
        }
    }
    It 'applies the same bounds when names are shown but licensed users cannot be listed' {
        $Rows = @((New-RRow 'a@x.com' ''), (New-RRow 'b@x.com' ''), (New-RRow 'gone@x.com' ''))
        Set-RGraph -Skus @(New-RSku 2) -Rows $Rows -Users 'throw:400 Bad Request'
        Test-MPAIGOV1088 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Found 2 of 2 assigned' -and $Result -match "couldn't be listed" -and $Result -notmatch 'gone@x.com' -and $Result -notmatch '\| User \|'
        }
    }
    It 'passes when every report row is active' {
        Set-RGraph -Skus @(New-RSku 2) -Rows @((New-RHidden 1 (RDay 1)), (New-RHidden 2 (RDay 5))) -Users @()
        Test-MPAIGOV1088 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. Every Copilot user in the usage report was active in the last 30 days\.' -and $Result -cmatch 'hides user names' }
    }
}
