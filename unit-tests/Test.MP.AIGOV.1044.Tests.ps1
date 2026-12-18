BeforeAll {
    # Security & Compliance PowerShell isn't loaded in unit tests; give Pester a command to mock.
    function Get-UnifiedAuditLogRetentionPolicy { param([Parameter(ValueFromRemainingArguments)]$Rest) }
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1044.ps1"
}

Describe 'Test-MPAIGOV1044' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }
    It 'passes a six month minimum on the 180 day default (issue #69)' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @() }
        Test-MPAIGOV1044 -MinimumRetention SixMonths | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '180-day default' }
    }

    It 'skips when a narrowed policy could keep some records for less than six months (issue #69)' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'VIP'; RecordTypes = @('CopilotInteraction'); UserIds = @('a@contoso.com'); RetentionDuration = 'ThreeMonths' }) }
        Test-MPAIGOV1044 -MinimumRetention SixMonths | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check' }
    }


    It 'passes when a policy keeps CopilotInteraction for twelve months' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'AI audit'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'TwelveMonths' }) }
        Test-MPAIGOV1044 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $Result -cmatch "^Well done\. 'AI audit' keeps CopilotInteraction audit records for TwelveMonths \(minimum TwelveMonths\)\." -and
            $Result -cmatch 'no audit retention policy covers ConnectedAIAppInteraction'
        }
    }

    It 'fails Medium when retention is shorter than the minimum' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'AI audit'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'SixMonths' }) }
        Test-MPAIGOV1044 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'SixMonths, less than' }
    }

    It 'ignores a policy narrowed to some users and fails' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'VIP'; RecordTypes = @('CopilotInteraction'); UserIds = @('ceo@contoso.com'); RetentionDuration = 'TenYears' }) }
        Test-MPAIGOV1044 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '180 days' }
    }

    It 'honors a higher minimum' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'AI audit'; RecordTypes = @('CopilotInteraction', 'ConnectedAIAppInteraction'); RetentionDuration = 'TwelveMonths' }) }
        Test-MPAIGOV1044 -MinimumRetention TenYears | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'ConnectedAIAppInteraction records are kept' }
    }

    It 'uses the highest-priority policy, not the longest (issue #58)' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(
                @{ Name = 'Long'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'TenYears'; Priority = 100 }
                @{ Name = 'Short'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'ThreeMonths'; Priority = 5 }
            ) }
        Test-MPAIGOV1044 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "highest-priority.*'Short'.*ThreeMonths" }
    }

    It 'treats empty RecordTypes as all record types' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'Everything'; RecordTypes = @(); RetentionDuration = 'TwelveMonths'; Priority = 1 }) }
        Test-MPAIGOV1044 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match "ConnectedAIAppInteraction records are kept for TwelveMonths by 'Everything'" }
    }

    It 'fails when a catch-all 30 day policy outranks a longer Copilot policy' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(
                @{ Name = 'Copilot'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'TenYears'; Priority = 50 }
                @{ Name = 'Catch all'; RecordTypes = $null; RetentionDuration = 'ThirtyDays'; Priority = 1 }
            ) }
        Test-MPAIGOV1044 | Should -Be $false
    }

    It 'skips on a duration it does not recognize' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(@{ Name = 'New'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'Forever'; Priority = 1 }) }
        Test-MPAIGOV1044 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Forever' -and
            $SkippedCustomReason -ceq "The audit retention policy that applies to CopilotInteraction, 'New', has a duration this test doesn't recognize: 'Forever'."
        }
    }

    It 'skips when two policies apply and priority cannot be read' {
        Mock Get-UnifiedAuditLogRetentionPolicy { @(
                @{ Name = 'A'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'TenYears' }
                @{ Name = 'B'; RecordTypes = @('CopilotInteraction'); RetentionDuration = 'ThreeMonths' }
            ) }
        Test-MPAIGOV1044 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and
            $SkippedCustomReason -ceq "2 audit retention policies cover CopilotInteraction and their priority couldn't be read, so the one that applies can't be told."
        }
    }

    It 'skips when the cmdlet is not available' {
        Mock Get-UnifiedAuditLogRetentionPolicy { throw [System.Management.Automation.CommandNotFoundException]::new('Get-UnifiedAuditLogRetentionPolicy is not recognized') }
        Test-MPAIGOV1044 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotConnectedSecurityCompliance' }
    }

    It 'skips <Reason> when reading the policies fails with <Message>' -ForEach @(
        @{ Message = '403 Forbidden'; Reason = 'NotLicensedAdvAudit' }
        @{ Message = 'The caller is not licensed for this operation'; Reason = 'NotLicensedAdvAudit' }
        @{ Message = '503 Service unavailable'; Reason = 'Error' }
    ) {
        $script:Message = $Message
        Mock Get-UnifiedAuditLogRetentionPolicy { throw $script:Message }
        Test-MPAIGOV1044 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { [string]$SkippedBecause -eq $Reason }
        if ($Reason -eq 'Error') {
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $SkippedError.Exception.Message -cmatch '503 Service unavailable' }
        }
    }
}
