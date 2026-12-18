BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1049.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1050.ps1"
}

Describe 'Test-MPAIGOV1049' {
    BeforeEach { Mock Add-MtTestResultDetail {} }
    It 'lists blueprints blocked one by one without passing on them (issue #69)' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'ExternalUserSharingOnly'; RestrictExternalSharingForAgents = $false; RestrictExternalSharing = @('blueprint-1') } }
        Test-MPAIGOV1049 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'blueprint-1' }
    }


    It 'passes when agents are restricted from external sharing' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'ExternalUserAndGuestSharing'; RestrictExternalSharingForAgents = $true } }
        Test-MPAIGOV1049 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch "^Well done\. Agentic users can't share" -and $Result -cmatch '\| RestrictExternalSharingForAgents \| True \|' }
    }

    It 'passes when external sharing is off for the tenant' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'Disabled'; RestrictExternalSharingForAgents = $false } }
        Test-MPAIGOV1049 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. External sharing is off for the whole tenant' }
    }

    It 'fails Medium when agents can share externally' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'ExternalUserSharingOnly'; RestrictExternalSharingForAgents = $false } }
        Test-MPAIGOV1049 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'ExternalUserSharingOnly' }
    }

    It 'skips when the setting is not returned and sharing is on' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'ExternalUserSharingOnly' } }
        Test-MPAIGOV1049 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'preview' }
    }

    It 'passes without the setting when sharing is off' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'Disabled' } }
        Test-MPAIGOV1049 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. External sharing is off' -and $Result -cmatch '\| RestrictExternalSharingForAgents \| Not returned \|' }
    }

    It 'skips when SharePoint cannot be read' {
        Mock Get-MtSpo { throw 'not connected' }
        Test-MPAIGOV1049 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq "Couldn't read the SharePoint tenant settings." }
    }
}

Describe 'Test-MPAIGOV1050' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'passes when neither control is delegated' {
        Mock Get-MtSpo { [pscustomobject]@{ DelegateRestrictedContentDiscoverabilityManagement = $false; DelegateRestrictedAccessControlManagement = $false } }
        Test-MPAIGOV1050 | Should -Be $true
    }

    It 'fails Low when content discovery is delegated' {
        Mock Get-MtSpo { [pscustomobject]@{ DelegateRestrictedContentDiscoverabilityManagement = $true; DelegateRestrictedAccessControlManagement = $false } }
        Test-MPAIGOV1050 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'change 1 restriction' -and $Result -match 'DelegateRestrictedContentDiscoverabilityManagement \| True \| Fail'
        }
    }

    It 'reads the PnP names (...Configuration)' {
        Mock Get-MtSpo { [pscustomobject]@{ DelegateRestrictedContentDiscoveryConfiguration = $false; DelegateRestrictedAccessControlConfiguration = $true } }
        Test-MPAIGOV1050 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'DelegateRestrictedAccessControlConfiguration \| True \| Fail' -and $Result -match 'DelegateRestrictedContentDiscoveryConfiguration \| False \| Pass'
        }
    }

    It 'skips as partial when only one setting is returned and it is safe (issue #113)' {
        Mock Get-MtSpo { [pscustomobject]@{ DelegateRestrictedAccessControlManagement = $false } }
        Test-MPAIGOV1050 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: ' -and $Result -match 'Not returned' }
    }

    It 'fails Low when the one setting returned is delegated, even though the other is missing' {
        Mock Get-MtSpo { [pscustomobject]@{ DelegateRestrictedAccessControlManagement = $true } }
        Test-MPAIGOV1050 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -cmatch 'change 1 restriction' -and $Result -cmatch 'DelegateRestrictedContentDiscoveryConfiguration \| - \| Not returned'
        }
    }

    It 'skips when neither setting is returned' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'Disabled' } }
        Test-MPAIGOV1050 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^SharePoint didn't return the delegation settings" }
    }

    It 'skips when SharePoint cannot be read' {
        Mock Get-MtSpo { throw 'not connected' }
        Test-MPAIGOV1050 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq "Couldn't read the SharePoint tenant settings." }
    }
}

Describe 'Test-MPAIGOV1051' {
    BeforeAll { . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1051.ps1" }
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It 'passes when the disclaimer is on' {
        Mock Get-MtSpo { [pscustomobject]@{ EnableAgentWorkerSharingDisclaimer = $true } }
        Test-MPAIGOV1051 | Should -Be $true
    }

    It 'fails Low when the disclaimer is off' {
        Mock Get-MtSpo { [pscustomobject]@{ EnableAgentWorkerSharingDisclaimer = $false } }
        Test-MPAIGOV1051 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'EnableAgentWorkerSharingDisclaimer \| False' }
    }

    It 'skips when the setting is not returned' {
        Mock Get-MtSpo { [pscustomobject]@{ SharingCapability = 'Disabled' } }
        Test-MPAIGOV1051 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'preview' }
    }

    It 'skips when SharePoint cannot be read' {
        Mock Get-MtSpo { throw 'not connected' }
        Test-MPAIGOV1051 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq "Couldn't read the SharePoint tenant settings." }
    }
}
