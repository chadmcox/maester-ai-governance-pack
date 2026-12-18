BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1099.ps1"

    $script:UsersUri = '^users/microsoft\.graph\.agentUser$'
    $script:PoliciesUri = '^identity/conditionalAccess/policies$'

    function New-AgentUser([string]$Name, [object]$Enabled = $true) {
        [pscustomobject]@{ id = "au-$Name"; displayName = $Name; userPrincipalName = "$Name@contoso.com"; accountEnabled = $Enabled }
    }

    function New-CaPolicy {
        param(
            [string]$Name, [string]$State = 'enabled', [string[]]$IncludeUsers = @(), [string[]]$ExcludeUsers = @(),
            [object]$Agents, [string[]]$Apps = @('All')
        )
        $Conditions = [ordered]@{
            users        = [pscustomobject]@{ includeUsers = $IncludeUsers; excludeUsers = $ExcludeUsers }
            applications = [pscustomobject]@{ includeApplications = $Apps }
        }
        if ($Agents) { $Conditions.agents = $Agents }
        [pscustomobject]@{ id = "id-$Name"; displayName = $Name; state = $State; conditions = [pscustomobject]$Conditions }
    }

    function Set-Data([object[]]$Users, [object[]]$Policies) {
        Set-AIGovGraphRoute @(
            , @($script:UsersUri, $Users)
            , @($script:PoliciesUri, $Policies)
        )
    }
}

Describe 'Test-MPAIGOV1099' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when there are no agent users and notes an existing all-agent-users policy' {
        Set-Data @() @((New-CaPolicy 'Agent users' -IncludeUsers 'AllAgentIdUsers'))
        Test-MPAIGOV1099 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'no agent users' -and $Result -match 'already targets all agent users' }
    }

    It 'reads agent users from v1.0 and policies from beta, and passes when every enabled agent user is covered' {
        Set-Data @((New-AgentUser 'Alpha'), (New-AgentUser 'Beta'), (New-AgentUser 'Off' $false)) @(
            (New-CaPolicy 'All agent users' -IncludeUsers 'AllAgentIdUsers' -ExcludeUsers 'au-Beta')
            (New-CaPolicy 'Beta only' -IncludeUsers 'au-Beta' -Apps 'app-1')
        )
        Test-MPAIGOV1099 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $ApiVersion -eq 'v1.0' -and $RelativeUri -eq 'users/microsoft.graph.agentUser' }
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $ApiVersion -eq 'beta' -and $RelativeUri -eq 'identity/conditionalAccess/policies' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $null -eq $Severity -and $Result -match 'All 2 enabled agent user\(s\) are covered by 2' -and
            $Result -match 'Beta only \(app-1\)' -and $Result -match '1 disabled agent user'
        }
    }

    It 'accepts the agents.includeAgentUsers shape that Maester core reads' {
        Set-Data @((New-AgentUser 'Alpha')) @((New-CaPolicy 'Agents condition' -Agents ([pscustomobject]@{ includeAgentUsers = @('All'); excludeAgentUsers = @() })))
        Test-MPAIGOV1099 | Should -Be $true
    }

    It 'passes when every agent user is disabled' {
        Set-Data @((New-AgentUser 'Off' $false)) @()
        Test-MPAIGOV1099 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'All 1 agent user\(s\) are disabled' }
    }

    It 'fails High when only a user policy and a report-only agent user policy exist' {
        Set-Data @((New-AgentUser 'Alpha'), (New-AgentUser 'Beta')) @(
            (New-CaPolicy 'MFA for all users' -IncludeUsers 'All')
            (New-CaPolicy 'Block agent users' -State 'enabledForReportingButNotEnforced' -IncludeUsers 'AllAgentIdUsers')
        )
        Test-MPAIGOV1099 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -match 'No enabled Conditional Access policy applies to any of the 2' -and
            $Result -match '\| Alpha \| Alpha@contoso.com \| au-Alpha \|' -and $Result -match 'Block agent users \(enabledForReportingButNotEnforced\)' -and
            $Result -notmatch 'MFA for all users'
        }
    }

    It 'fails Medium when a policy names only some agent users' {
        Set-Data @((New-AgentUser 'Alpha'), (New-AgentUser 'Beta')) @((New-CaPolicy 'Alpha only' -IncludeUsers 'au-Alpha'))
        Test-MPAIGOV1099 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match '1 of 2 enabled agent user' -and $Result -match 'au-Beta' -and $Result -notmatch '\| au-Alpha \|'
        }
    }

    It 'fails Medium when the all-agent-users policy excludes an agent user that no other policy covers' {
        Set-Data @((New-AgentUser 'Alpha'), (New-AgentUser 'Beta')) @((New-CaPolicy 'All agent users' -IncludeUsers 'AllAgentIdUsers' -ExcludeUsers 'au-Beta'))
        Test-MPAIGOV1099 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'Medium' -and $Result -match 'au-Beta' }
    }

    It 'skips as not authorized on a 403' {
        Set-AIGovGraphRoute @(, @($script:UsersUri, 'throw:403 Forbidden'))
        Test-MPAIGOV1099 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips with an error when the policies can not be read' {
        Set-AIGovGraphRoute @(
            , @($script:UsersUri, @((New-AgentUser 'Alpha')))
            , @($script:PoliciesUri, 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1099 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}
