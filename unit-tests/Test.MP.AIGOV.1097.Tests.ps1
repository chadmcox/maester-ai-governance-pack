BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1097.ps1"

    $Route = '^servicePrincipals/microsoft\.graph\.agentIdentity$'

    # Sets is a hashtable of attribute set name to a hashtable of attributes, shaped as Graph returns them.
    function New-AgentIdentity([string]$Name, [hashtable]$Sets, [object]$Enabled = $true) {
        $Attributes = $null
        if ($Sets) {
            $Attributes = [pscustomobject]@{}
            foreach ($SetName in $Sets.Keys) {
                $Set = [ordered]@{ '@odata.type' = '#microsoft.graph.customSecurityAttributeValue' }
                foreach ($Key in $Sets[$SetName].Keys) { $Set[$Key] = $Sets[$SetName][$Key] }
                $Attributes | Add-Member -NotePropertyName $SetName -NotePropertyValue ([pscustomobject]$Set)
            }
        }
        [pscustomobject]@{ id = "id-$Name"; displayName = $Name; accountEnabled = $Enabled; customSecurityAttributes = $Attributes }
    }
}

Describe 'Test-MPAIGOV1097' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'reads agent identities from v1.0 with customSecurityAttributes selected' {
        Set-AIGovGraphRoute @(, @($Route, @((New-AgentIdentity 'Tagged' @{ AgentAttributes = @{ AgentApprovalStatus = 'IT_Approved' } }))))
        Test-MPAIGOV1097 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
            $ApiVersion -eq 'v1.0' -and $Select -contains 'customSecurityAttributes' -and $Select -contains 'accountEnabled'
        }
    }

    It 'passes when every enabled agent identity has an attribute, and ignores disabled ones' {
        Set-AIGovGraphRoute @(, @($Route, @(
                    (New-AgentIdentity 'HR agent' @{ AgentAttributes = @{ AgentApprovalStatus = 'HR_Approved' } })
                    (New-AgentIdentity 'Finance agent' @{ Classification = @{ Tier = 'High' } })
                    (New-AgentIdentity 'Old agent' $null $false)
                )))
        Test-MPAIGOV1097 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'All 2 enabled' -and $Result -match 'AgentAttributes \(1\)' -and $Result -match 'Classification \(1\)' -and $Result -match '1 disabled'
        }
    }

    It 'accepts attributes returned as hashtables' {
        $Identity = @{ id = 'id-h'; displayName = 'Hashtable agent'; accountEnabled = $true
            customSecurityAttributes = @{ AgentAttributes = @{ '@odata.type' = '#microsoft.graph.customSecurityAttributeValue'; AgentApprovalStatus = 'New' } }
        }
        Set-AIGovGraphRoute @(, @($Route, @($Identity)))
        Test-MPAIGOV1097 | Should -Be $true
    }

    It 'fails Low for enabled identities with no attribute when another identity shows the read works' {
        Set-AIGovGraphRoute @(, @($Route, @(
                    (New-AgentIdentity 'Tagged' @{ AgentAttributes = @{ AgentApprovalStatus = 'IT_Approved' } })
                    (New-AgentIdentity 'Rogue | <agent>' $null)
                    (New-AgentIdentity 'Annotation only' @{ AgentAttributes = @{} })
                    (New-AgentIdentity 'Disabled untagged' $null $false)
                )))
        Test-MPAIGOV1097 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 2 of 3 enabled' -and $Result -match 'Rogue &#124; &lt;agent&gt;' -and
            $Result -match 'Annotation only' -and $Result -notmatch 'Disabled untagged' -and $Result -notmatch 'Other attribute sets'
        }
    }

    It 'caps the list at 50 identities and gives the count' {
        $Untagged = foreach ($Index in 1..60) { New-AgentIdentity ('Agent {0:D2}' -f $Index) $null }
        Set-AIGovGraphRoute @(, @($Route, @(@((New-AgentIdentity 'Tagged' @{ AgentAttributes = @{ AgentApprovalStatus = 'New' } })) + @($Untagged))))
        Test-MPAIGOV1097 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'Found 60 of 61' -and $Result -match 'Showing the first 50 of 60' -and $Result -match 'Agent 50' -and $Result -notmatch 'Agent 51'
        }
    }

    It 'counts only the configured attribute set' {
        Set-AIGovGraphRoute @(, @($Route, @(
                    (New-AgentIdentity 'Approved' @{ AgentAttributes = @{ AgentApprovalStatus = 'IT_Approved' } })
                    (New-AgentIdentity 'Other set only' @{ Engineering = @{ Project = 'Baker' } })
                )))
        Test-MPAIGOV1097 -AttributeSet 'AgentAttributes' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Found 1 of 2' -and $Result -match "attribute set 'AgentAttributes'" -and
            $Result -match 'Other attribute sets' -and $Result -match '\| Other set only \| id-Other set only \| Engineering \|' -and $Result -notmatch '\| Approved \|'
        }

        Test-MPAIGOV1097 | Should -Be $true
    }

    It 'skips when no identity has an attribute in the configured set, naming the sets it saw' {
        Set-AIGovGraphRoute @(, @($Route, @((New-AgentIdentity 'Other set only' @{ Engineering = @{ Project = 'Baker' } }))))
        Test-MPAIGOV1097 -AttributeSet 'AgentAttributes' | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match "attribute set 'AgentAttributes'" -and $SkippedCustomReason -match 'Engineering \(1\)' -and $SkippedCustomReason -match 'AIGOV.AgentAttributeSet'
        }
    }

    It 'skips instead of failing when no identity returns any attribute, since a missing role looks the same' {
        Set-AIGovGraphRoute @(, @($Route, @((New-AgentIdentity 'A' $null), (New-AgentIdentity 'B' $null))))
        Test-MPAIGOV1097 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'None of the 2' -and $SkippedCustomReason -match 'Attribute Assignment Reader' -and $SkippedCustomReason -match 'CustomSecAttributeAssignment\.Read\.All'
        }
    }

    It 'skips when there are no agent identities' {
        Set-AIGovGraphRoute @(, @($Route, @()))
        Test-MPAIGOV1097 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'No agent identities' }
    }

    It 'skips when every agent identity is disabled' {
        Set-AIGovGraphRoute @(, @($Route, @((New-AgentIdentity 'Off' @{ AgentAttributes = @{ AgentApprovalStatus = 'New' } } $false))))
        Test-MPAIGOV1097 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'None of the 1 agent identities is enabled' }
    }

    It 'skips as not authorized on a 403, naming the permission and the role' {
        Set-AIGovGraphRoute @(, @($Route, 'throw:403 Forbidden'))
        Test-MPAIGOV1097 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'CustomSecAttributeAssignment\.Read\.All' -and $Result -match 'Attribute Assignment Reader'
        }
    }

    It 'skips with an error on any other failure' {
        Set-AIGovGraphRoute @(, @($Route, 'throw:500 Internal Server Error'))
        Test-MPAIGOV1097 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}
