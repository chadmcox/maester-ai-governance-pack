BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1085.ps1"

    function New-AgentIdentity([string]$Name, [string]$State, [object]$Enabled = $true) {
        $Identity = @{ id = "id-$Name"; displayName = $Name; accountEnabled = $Enabled }
        if ($State) {
            $Identity.lifecyclePolicyComplianceState = $State
            $Identity.lifecyclePolicyComplianceStateReason = "$Name reason"
            $Identity.lifecyclePolicyComplianceStateLastModifiedDateTime = '2026-12-01T10:00:00Z'
        }
        $Identity
    }
}

Describe 'Test-MPAIGOV1085' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'reads agent identities from beta with the lifecycle properties selected' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @((New-AgentIdentity 'Good' 'compliant'))))
        Test-MPAIGOV1085 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
            $ApiVersion -eq 'beta' -and $Select -contains 'lifecyclePolicyComplianceState' -and $Select -contains 'lifecyclePolicyNonComplianceDisablementDateTime'
        }
    }

    It 'passes when no agent identity exists' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @()))
        Test-MPAIGOV1085 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'No agent identities were found.' }
    }

    It 'fails Medium for a non-compliant identity that is still enabled, and lists only that one' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @(
                    (New-AgentIdentity 'Stale agent' 'nonCompliant' $true)
                    (New-AgentIdentity 'Already off' 'nonCompliant' $false)
                    (New-AgentIdentity 'Warned' 'warning')
                    (New-AgentIdentity 'Warned and notified' 'warningNotify')
                    (New-AgentIdentity 'Fine' 'compliant')
                    (New-AgentIdentity 'No state' $null)
                )))
        Test-MPAIGOV1085 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 1 enabled' -and $Result -match 'Stale agent' -and $Result -match 'Stale agent reason' -and
            $Result -notmatch 'Already off' -and $Result -notmatch '\| Warned' -and
            $Result -match '2 agent identit.*warning period' -and $Result -match '1 non-compliant .* already disabled' -and $Result -match '1 agent identit.* no compliance state'
        }
    }

    It 'shows the disablement date column only when a finding has one' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @((New-AgentIdentity 'Stale agent' 'nonCompliant' $true))))
        Test-MPAIGOV1085 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -notmatch 'Disabled by policy on' }

        $Again = New-AgentIdentity 'Turned on again' 'nonCompliant' $true
        $Again.lifecyclePolicyNonComplianceDisablementDateTime = '2026-12-02T10:00:00Z'
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @($Again)))
        Test-MPAIGOV1085 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Disabled by policy on' -and $Result -match '2026' }
    }

    It 'passes when the only non-compliant identities are already disabled' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @((New-AgentIdentity 'Already off' 'nonCompliant' $false), (New-AgentIdentity 'Fine' 'compliant'))))
        Test-MPAIGOV1085 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. None of the 2' }
    }

    It 'skips when no identity returns a compliance state' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @((New-AgentIdentity 'A' $null), (New-AgentIdentity 'B' $null))))
        Test-MPAIGOV1085 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'None of the 2' }
    }

    It 'skips as not authorized on a 403' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', 'throw:403 Forbidden'))
        Test-MPAIGOV1085 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentity\.Read\.All' }
    }

    It 'skips with an error on any other failure' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals/microsoft\.graph\.agentIdentity$', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1085 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }
}
