BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1091.ps1"

    $script:CopilotApps = @('User:M365Copilot', 'User:CopilotForSecurity', 'User:CopilotinFabricPowerBI', 'User:CopilotStudio', 'User:CopilotinBusinessApplicationplatformsSales', 'User:SQLCopilot')
    $script:AppPolicy = @{ Name = 'Copilot experiences'; Enabled = $true; Applications = $CopilotApps }
    $script:TeamsChatAppPolicy = @{ Name = 'Teams chats only'; Enabled = $true; Applications = @('User:TeamsChatUserInteractions') }
    $script:LegacyPolicy = @{ Name = 'Teams chats and Copilot'; Enabled = $true; TeamsChatLocation = @('All'); Workload = 'Exchange, SharePoint, OneDriveForBusiness, Skype, ModernGroup' }
    $script:MailPolicy = @{ Name = 'Mailboxes'; Enabled = $true; ExchangeLocation = @('All') }
}

Describe 'Test-MPAIGOV1091' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when an enabled app retention policy includes M365Copilot, without reading legacy policies' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @($AppPolicy) } else { @($LegacyPolicy) } }
        Test-MPAIGOV1091 | Should -Be $true
        Should -Invoke Get-MtExo -Times 0 -Exactly -ParameterFilter { $Request -eq 'RetentionCompliancePolicy' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '^Well done' -and $Result -match 'Copilot experiences' }
    }

    It 'fails Medium when only a legacy Teams chats and Copilot policy covers Copilot' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @($TeamsChatAppPolicy) } else { @($LegacyPolicy, $MailPolicy) } }
        Test-MPAIGOV1091 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Jan 15, 2027' -and $Result -match 'Teams chats and Copilot \| All' -and $Result -notmatch 'Mailboxes'
        }
    }

    It 'fails and names a turned-off Copilot app policy that would otherwise pass' {
        $Off = $AppPolicy.Clone(); $Off.Enabled = $false
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @($Off) } else { @($LegacyPolicy) } }
        Test-MPAIGOV1091 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'turned off: Copilot experiences' }
    }

    It 'does not count a legacy policy already made Teams-only' {
        $Split = $LegacyPolicy.Clone(); $Split.Applications = @('User:TeamsChatUserInteractions')
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @() } else { @($Split) } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'MT\.1176' }
    }

    It 'skips, leaving the finding to MT.1176, when neither surface covers Copilot' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @($TeamsChatAppPolicy) } else { @($MailPolicy) } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'MT\.1176' }
    }

    It 'skips with the error, never failing on the legacy result, when the app policy read fails' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { throw 'The service is unavailable.' } else { @($LegacyPolicy) } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -ceq 'The service is unavailable.' }
    }

    It 'skips as not authorized when the app policy read is denied' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { throw 'Access denied: you are not authorized to run this cmdlet.' } else { @($LegacyPolicy) } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips when only Get-AppRetentionCompliancePolicy is unavailable' {
        Mock Get-MtExo {
            if ($Request -eq 'AppRetentionCompliancePolicy') { throw [System.Management.Automation.CommandNotFoundException]::new("The term 'Get-AppRetentionCompliancePolicy' is not recognized") }
            @($LegacyPolicy)
        }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match "Get-AppRetentionCompliancePolicy isn't available" }
    }

    It 'skips when Security & Compliance is not connected' {
        Mock Get-MtExo { throw [System.Management.Automation.CommandNotFoundException]::new("The term 'Get-$Request' is not recognized") }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotConnectedSecurityCompliance' }
    }

    It 'skips as not authorized when only the legacy policy read is denied' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @($TeamsChatAppPolicy) } else { throw '403 Forbidden' } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
        Should -Invoke Add-MtTestResultDetail -Times 0 -ParameterFilter { $SkippedBecause -eq 'Error' -or $SkippedBecause -eq 'Custom' }
    }

    It 'skips with the error when the legacy policy read fails for another reason' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @() } else { throw 'The service is unavailable.' } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -ceq 'The service is unavailable.' }
    }

    It 'skips with an error when Get-MtExo returns text instead of legacy policies' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @() } else { 'Unknown request RetentionCompliancePolicy' } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -cmatch "^Get-MtExo couldn't read retention policies" }
    }

    It 'skips with an error, never passing or failing, when Get-MtExo returns text instead of app policies' {
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { 'Unknown request AppRetentionCompliancePolicy' } else { @($LegacyPolicy) } }
        Test-MPAIGOV1091 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -cmatch "^Get-MtExo couldn't read app retention policies" }
    }

    It 'fails for a legacy policy that lists the Microsoft Copilot location' {
        $Legacy = @{ Name = 'Copilot interactions'; Enabled = $true; MicrosoftCopilotLocation = @('All') }
        Mock Get-MtExo { if ($Request -eq 'AppRetentionCompliancePolicy') { @() } else { @($Legacy) } }
        Test-MPAIGOV1091 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -cmatch '\| Copilot interactions \| Not listed \|' }
    }
}
