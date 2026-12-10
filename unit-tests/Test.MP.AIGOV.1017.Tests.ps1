BeforeAll {
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1017.ps1"
}

Describe 'Test-MPAIGOV1017' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when an enabled policy uses a dynamic agentIdServicePrincipalFilter' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Dynamic agent policy'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @()
                            agentIdServicePrincipalFilter   = [pscustomobject]@{ rule = "agentType eq 'all'" }
                        }
                        agentIdRiskLevels  = @()
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq $null }
    }

    It 'passes when an enabled policy uses agentIdRiskLevels' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Risk-based agent policy'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @()
                            agentIdServicePrincipalFilter   = $null
                        }
                        agentIdRiskLevels  = @('high')
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $true
    }

    It 'reports Partial (Medium) when the only enabled agent-targeting policy uses a static ID list' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Static agent policy'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @('agent-sp-1', 'agent-sp-2')
                            agentIdServicePrincipalFilter   = $null
                        }
                        agentIdRiskLevels  = @()
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Partial coverage' -and $Result -match 'policy-1'
        }
    }

    It 'fails High when no Conditional Access policy targets agent identities at all' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Unrelated policy'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @()
                            agentIdServicePrincipalFilter   = $null
                        }
                        agentIdRiskLevels  = @()
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -match 'no enabled policy targets agent'
        }
    }

    It 'fails High when agent-targeting policies exist but none is enabled' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Report-only agent policy'
                    state       = 'enabledForReportingButNotEnforced'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @('agent-sp-1')
                            agentIdServicePrincipalFilter   = $null
                        }
                        agentIdRiskLevels  = @()
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -match 'report-only or off'
        }
    }

    It 'fails High when ordinary policies have null clientApplications and agentIdRiskLevels (issue #71)' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Require MFA for all users'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = $null
                        agentIdRiskLevels  = $null
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -match 'no enabled policy targets agent'
        }
    }

    It 'fails High when the agent properties are absent from the policy' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Block legacy auth'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{ includeServicePrincipals = @() }
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' }
    }

    It 'does not count agentIdRiskLevels none as agent targeting' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'User policy'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = $null
                        agentIdRiskLevels  = 'none'
                    }
                }
            )
        }

        Test-MPAIGOV1017 | Should -Be $false
    }

    It 'passes when agentIdRiskLevels is a flags string' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Block risky agents'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{ includeAgentIdServicePrincipals = @('All') }
                        agentIdRiskLevels  = 'medium,high'
                    }
                }
            )
        }

        Test-MPAIGOV1017 | Should -Be $true
    }

    It 'passes when an enabled policy includes All agent identities (issue #42)' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Block agent identity authentication'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @('All')
                            excludeAgentIdServicePrincipals = @()
                        }
                        agentIdRiskLevels  = $null
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq $null -and $Result -notmatch 'exclude agent identities'
        }
    }

    It 'lists excluded agent identities on a passing All agent identities policy' {
        Mock Invoke-MtGraphRequest {
            @(
                [pscustomobject]@{
                    id          = 'policy-1'
                    displayName = 'Block all but approved agents'
                    state       = 'enabled'
                    conditions  = [pscustomobject]@{
                        clientApplications = [pscustomobject]@{
                            includeAgentIdServicePrincipals = @('All')
                            excludeAgentIdServicePrincipals = @('agent-sp-1', 'agent-sp-2')
                        }
                        agentIdRiskLevels  = $null
                    }
                }
            )
        }

        $result = Test-MPAIGOV1017

        $result | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'exclude agent identities' -and $Result -match '\| policy-1 \| .* \| 2 \|'
        }
    }

    It 'skips with NotAuthorized on a 403' {
        Mock Invoke-MtGraphRequest { throw 'Request failed: 403 Forbidden' }

        $result = Test-MPAIGOV1017

        $result | Should -Be $null
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }
}

