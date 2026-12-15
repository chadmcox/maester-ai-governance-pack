BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1086.ps1"

    # Invoke-MgGraphRequest belongs to Microsoft.Graph.Authentication, which the unit test run doesn't load.
    function Invoke-MgGraphRequest { [CmdletBinding()] param([string]$Method, [string]$Uri, [hashtable]$Headers) }

    function New-Alert([string]$Id, [string]$Type, [string]$State = 'active') {
        @{
            id = $Id; alertType = $Type; state = $State; scenario = 'agentId'; createdDateTime = "2026-12-0${Id}T08:00:00Z"
            enrichment = @{ impacts = @(@{ resourceType = 'servicePrincipal'; impactedCount = '7' }) }
        }
    }
}

Describe 'Test-MPAIGOV1086' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'asks for the unknown enum members and reads the beta alerts list' {
        Mock Invoke-MgGraphRequest { @{ value = @() } }
        Test-MPAIGOV1086 | Should -BeNullOrEmpty
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'GET' -and $Uri -eq '/beta/reports/healthMonitoring/alerts' -and $Headers.Prefer -eq 'include-unknown-enum-members'
        }
    }

    It 'passes when only resolved Agent ID alerts and other alert types exist' {
        Mock Invoke-MgGraphRequest { @{ value = @((New-Alert '1' 'agentIdAutonomousSignInFailure' 'resolved'), (New-Alert '2' 'mfaSignInFailure' 'active'), (New-Alert '3' 'unknownFutureValue' 'active')) } }
        Test-MPAIGOV1086 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'No Agent ID sign-in failure alert is active' -and $Result -match 'Read 3 health monitoring alert' -and $Result -match '1 for Agent ID sign-in failures, 1 of those resolved'
        }
    }

    It 'fails Medium for each active Agent ID alert, newest first, and ignores other types' {
        Mock Invoke-MgGraphRequest { @{ value = @(
                    (New-Alert '1' 'agentIdAutonomousSignInFailure' 'active')
                    (New-Alert '2' 'agentIdInteractiveSignInFailure' 'active')
                    (New-Alert '3' 'mfaSignInFailure' 'active')
                    (New-Alert '4' 'agentIdAutonomousSignInFailure' 'resolved')
                ) } }
        Test-MPAIGOV1086 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 active' -and $Result -match 'Autonomous sign-ins' -and $Result -match 'Interactive sign-ins' -and
            $Result -match '7 servicePrincipal' -and $Result -notmatch '\| 3 \|' -and $Result -notmatch '\| 4 \|' -and $Result.IndexOf('2026-12-02') -lt $Result.IndexOf('2026-12-01')
        }
    }

    It 'follows @odata.nextLink' {
        $script:Calls = 0
        Mock Invoke-MgGraphRequest {
            $script:Calls++
            if ($script:Calls -eq 1) { @{ value = @((New-Alert '1' 'mfaSignInFailure')); '@odata.nextLink' = 'https://graph.microsoft.com/beta/reports/healthMonitoring/alerts?$skiptoken=x' } }
            else { @{ value = @((New-Alert '2' 'agentIdInteractiveSignInFailure')) } }
        }
        Test-MPAIGOV1086 | Should -Be $false
        Should -Invoke Invoke-MgGraphRequest -Times 2 -Exactly
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Uri -match 'skiptoken=x' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 active' -and $Result -match 'Read 2 health monitoring alert' }
    }

    It 'skips as not authorized on a 403 or a license error' {
        Mock Invoke-MgGraphRequest { throw 'Response status code does not indicate success: Forbidden (403)' }
        Test-MPAIGOV1086 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'P1 or P2' }
    }

    It 'skips with an error on any other failure' {
        Mock Invoke-MgGraphRequest { throw '500 Internal Server Error' }
        Test-MPAIGOV1086 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }

    It 'skips when no alert of any type proves the tenant gets alerts (issue #52)' {
        Mock Invoke-MgGraphRequest { @{ value = @() } }
        Test-MPAIGOV1086 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '100 monthly active users' }
    }
}
