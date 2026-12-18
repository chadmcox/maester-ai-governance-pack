# Dev-only Pester unit tests for Get-AIGovClassicCopilotServicePrincipal (issue #60). Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovClassicCopilotServicePrincipal.ps1"
}

Describe 'Get-AIGovClassicCopilotServicePrincipal' {
    It 'returns each tagged service principal once, in first-seen order, leaving out Agent ID objects' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', @([pscustomobject]@{ id = 'ai' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @([pscustomobject]@{ id = 'bp' }))
            , @('^servicePrincipals$', @([pscustomobject]@{ id = 'sp1' }, [pscustomobject]@{ id = 'ai' }, [pscustomobject]@{ id = '' }), 'AgentCreatedBy:CopilotStudio')
            , @('^servicePrincipals$', @([pscustomobject]@{ id = 'sp1' }, [pscustomobject]@{ id = 'bp' }), "eq 'AgenticApp'")
            , @('^servicePrincipals$', @([pscustomobject]@{ id = 'sp2' }), 'power-virtual-agents-')
            , @('^servicePrincipals$', @())
        )
        @(Get-AIGovClassicCopilotServicePrincipal -Select 'id', 'accountEnabled').id | Should -Be @('sp1', 'sp2')
    }

    It 'runs the five tag searches with the requested properties' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals', @()))
        $Result = @(Get-AIGovClassicCopilotServicePrincipal -Select 'id', 'accountEnabled')
        $Result.Count | Should -Be 0
        foreach ($Tag in "t eq 'AgentCreatedBy:CopilotStudio'", "t eq 'AgenticApp'", "t eq 'AIAgentBuilder'", "t eq 'AgenticInstance'", "startswith(t,'power-virtual-agents-')") {
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
                [string]$RelativeUri[0] -eq 'servicePrincipals' -and $Filter -ceq "tags/any(t:$Tag)" -and ($Select -join ',') -ceq 'id,accountEnabled'
            }
        }
    }

    It 'leaves a read error to the caller' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals', 'throw:403 Forbidden'))
        { Get-AIGovClassicCopilotServicePrincipal } | Should -Throw -ExpectedMessage '*403*'
    }
}
