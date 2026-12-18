BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1043.ps1"

    $script:CopilotPolicy = @{
        Name = 'Copilot DLP'; Enabled = $true; Mode = 'Enable'; IsSimulationPolicy = $false
        Locations = '[{"Workload":"Applications","Location":"Copilot.M365","Inclusions":[{"Type":"Tenant","Identity":"All"}]}]'; EnforcementPlanes = @('CopilotExperiences')
    }
    $script:Block = @(@{ setting = 'ExcludeContentProcessing'; value = 'Block' })
    $script:SitRule = @{ Name = 'Block SIT prompts'; ParentPolicyName = 'Copilot DLP'; Disabled = $false; RestrictAccess = $Block; ContentContainsSensitiveInformation = @(@{ name = 'Credit Card Number' }) }
    $script:LabelRule = @{ Name = 'Block labels'; ParentPolicyName = 'Copilot DLP'; Disabled = $false; RestrictAccess = $Block; AdvancedRule = '{"Condition":{"SubConditions":[{"ConditionName":"ContentContainsSensitiveInformation","Value":[{"groups":[{"labels":[{"name":"guid","type":"Sensitivity"}]}]}]}]}}' }
    $script:WebRule = @{ Name = 'No web for SIT'; ParentPolicyName = 'Copilot DLP'; Disabled = $false; RestrictWebGrounding = $true; ContentContainsSensitiveInformation = @(@{ name = 'U.S. Social Security Number (SSN)' }) }
    $script:ExternalRule = @{ Name = 'No external mail'; ParentPolicyName = 'Copilot DLP'; Disabled = $false; RestrictAccess = $Block; FromScope = 'NotInOrganization' }
}

Describe 'Test-MPAIGOV1043' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when all four protections are on' {
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($SitRule, $LabelRule, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -Be $true
    }

    It 'fails Medium when the labeled-content rule is missing' {
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($SitRule, $WebRule) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Block labeled files and email \| Missing' -and $Result -match 'Block prompts with sensitive info types \| On'
        }
    }

    It 'fails Low when only web search and external email protections are missing' {
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($SitRule, $LabelRule) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' }
    }

    It 'fails Low and shows the scope when the policy includes only a pilot group (issue #57)' {
        $Pilot = $CopilotPolicy.Clone()
        $Pilot.Locations = '[{"Workload":"Applications","Location":"470f2276-e011-4e9d-a6ec-20768be3a4b0","Inclusions":[{"Type":"Group","Identity":"pilot@contoso.com"}]}]'
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($Pilot) } else { @($SitRule, $LabelRule, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'only part of the tenant' -and $Result -match 'pilot@contoso.com'
        }
    }

    It 'treats a policy limited to administrative units as part of the tenant' {
        $Unit = $CopilotPolicy.Clone(); $Unit.PolicyRBACScopes = @('au-1')
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($Unit) } else { @($SitRule, $LabelRule, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Low' -and $Result -match 'administrative unit' }
    }

    It 'passes a tenant-wide policy and lists its exclusions' {
        $Excl = $CopilotPolicy.Clone()
        $Excl.Locations = '[{"Workload":"Applications","Location":"470f2276-e011-4e9d-a6ec-20768be3a4b0","Inclusions":[{"Type":"Tenant","Identity":"All"}],"Exclusions":[{"Type":"Group","Identity":"exempt@contoso.com"}]}]'
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($Excl) } else { @($SitRule, $LabelRule, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'exempt@contoso.com' }
    }

    It 'skips when the scope of the only policy cannot be read' {
        $NoScope = $CopilotPolicy.Clone(); $NoScope.Locations = '[{"Workload":"Applications","Location":"Copilot.M365"}]'
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($NoScope) } else { @($SitRule, $LabelRule, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'apply to' }
    }

    It 'ignores rules in a simulation policy and skips, leaving the finding to MT.1175' {
        $Sim = $CopilotPolicy.Clone(); $Sim.Mode = 'TestWithNotifications'; $Sim.IsSimulationPolicy = $true
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($Sim) } else { @($SitRule) } }
        Test-MPAIGOV1043 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'MT.1175' }
    }

    It 'ignores a disabled rule' {
        $Off = $LabelRule.Clone(); $Off.Disabled = $true
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($SitRule, $Off, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -Be $false
    }

    It 'recognizes the observed UploadText block shape for sensitive prompts, not labeled grounding' {
        $Upload = $SitRule.Clone()
        $Upload.RestrictAccess = @(@{ setting = 'UploadText'; value = 'Block' })
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($Upload) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Block prompts with sensitive info types \| On' -and
            $Result -match 'Block labeled files and email \| Missing'
        }
    }

    It 'recognizes the portal shape: Block with no setting and HasActivity UploadText in AdvancedRule' {
        $Portal = @{
            Name = 'Portal prompt rule'; ParentPolicyName = 'Copilot DLP'; Disabled = $false
            RestrictAccess = @(@{ value = 'Block' })
            AdvancedRule = '{"Version":"1.0","Condition":{"Operator":"And","SubConditions":[{"ConditionName":"HasActivity","Value":"UploadText"},{"ConditionName":"ContentContainsSensitiveInformation","Value":[{"groups":[{"name":"Default","sensitivetypes":[{"name":"Credit Card Number"}]}]}]}]}}'
        }
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($Portal) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and
            $Result -match 'leave 3 of 4' -and
            $Result -match 'Block prompts with sensitive info types \| On' -and
            $Result -match 'Block labeled files and email \| Missing'
        }
    }

    It 'treats a Block with no setting and no prompt activity as a content-processing block' {
        $PortalLabels = $LabelRule.Clone()
        $PortalLabels.RestrictAccess = @(@{ value = 'Block' })
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($PortalLabels) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Block labeled files and email \| On' -and
            $Result -match 'Block prompts with sensitive info types \| Missing'
        }
    }

    It 'does not combine an allowed processing action with a different blocked action' {
        $Mixed = $LabelRule.Clone()
        $Mixed.RestrictAccess = @(
            @{ setting = 'ExcludeContentProcessing'; value = 'Allow' }
            @{ setting = 'UploadText'; value = 'Block' }
        )
        Mock Get-MtExo { if ($Request -eq 'DlpCompliancePolicy') { @($CopilotPolicy) } else { @($SitRule, $Mixed, $WebRule, $ExternalRule) } }
        Test-MPAIGOV1043 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Block labeled files and email \| Missing'
        }
    }

    It 'skips <Reason> when the DLP read fails with <Message>' -ForEach @(
        @{ Message = '403 Forbidden'; Reason = 'NotAuthorized' }
        @{ Message = 'Access denied'; Reason = 'NotAuthorized' }
        @{ Message = '503 Service unavailable'; Reason = 'Error' }
    ) {
        $script:Message = $Message
        Mock Get-MtExo { throw $script:Message }
        Test-MPAIGOV1043 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { [string]$SkippedBecause -eq $Reason }
        if ($Reason -eq 'Error') {
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $SkippedError.Exception.Message -cmatch '503 Service unavailable' }
        }
    }
}
