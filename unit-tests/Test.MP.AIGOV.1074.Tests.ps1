BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1074.ps1"

    # One blueprint (b1) and one blueprint principal (p1). Extra routes come first and win.
    function Set-OwnerRoute([object[]]$BlueprintOwners = @(), [object[]]$PrincipalOwners = @(), [object[]]$Extra = @()) {
        Set-AIGovGraphRoute ($Extra + @(
                , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
                , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one' }))
                , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', $BlueprintOwners)
                , @('^servicePrincipals/p1/microsoft\.graph\.agentIdentityBlueprintPrincipal/owners$', $PrincipalOwners)
                , @('^users/u1$', @{ id = 'u1'; userPrincipalName = 'one@contoso.com'; accountEnabled = $true; userType = 'Member' })
                , @('^users/u2$', @{ id = 'u2'; userPrincipalName = 'two@contoso.com'; accountEnabled = $false; userType = 'Member' })
                , @('^reports/authenticationMethods/userRegistrationDetails/', @{ methodsRegistered = @('windowsHelloForBusiness') })
            ))
    }
    function New-Owner([string]$Id, [string]$Type = '#microsoft.graph.user') { @{ '@odata.type' = $Type; id = $Id } }
}

Describe 'Test-MPAIGOV1074' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes for an enabled member with a passkey' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @())
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^users/u1$', @{ id = 'u1'; userPrincipalName = '<owner UPN>'; accountEnabled = $true; userType = 'Member' })
            , @('^reports/authenticationMethods/userRegistrationDetails/u1$', @{ methodsRegistered = @('passKeyDeviceBound') })
        )
        Test-MPAIGOV1074 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 user owner\(s\) of agent identity blueprints' -and $Result -cnotmatch "aren't users" }
    }

    It 'passes and notes owners that are not users' {
        Set-OwnerRoute -BlueprintOwners @((New-Owner 'u1'), (New-Owner 'sp1' '#microsoft.graph.servicePrincipal')) -PrincipalOwners @((New-Owner 'u1'))
        Test-MPAIGOV1074 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 user owner\(s\)' -and $Result -cmatch "1 owner\(s\) aren't users" }
    }

    It 'fails High for a disabled owner of a blueprint principal' {
        Set-OwnerRoute -PrincipalOwners @((New-Owner 'u2'))
        Test-MPAIGOV1074 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -cmatch '^Found 1 blueprint owner\(s\)' -and $Result -cmatch '\| two@contoso\.com \| Principal one \(principal\) \| disabled account \|'
        }
    }

    It 'still fails when the owners of another object cannot be read, and names it' {
        Set-OwnerRoute -BlueprintOwners @((New-Owner 'u2')) -Extra @(, @('^servicePrincipals/p1/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1074 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -cmatch "Couldn't read: owners of Principal one \(principal\)\. These aren't reflected in this result\.$"
        }
    }

    It 'skips as partial when the owners of a blueprint cannot be read' {
        Set-OwnerRoute -PrincipalOwners @((New-Owner 'u1')) -Extra @(, @('^applications/b1/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*owners of Blueprint one\.$' }
    }

    It 'skips as partial when an owner cannot be read' {
        Set-OwnerRoute -BlueprintOwners @((New-Owner 'u1')) -Extra @(, @('^users/u1$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*owner u1\.$' }
    }

    It 'skips with an error when the blueprints fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'fails High for a guest without a phishing-resistant method' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @())
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^users/u1$', @{ id = 'u1'; userPrincipalName = '<owner UPN>'; accountEnabled = $true; userType = 'Guest' })
            , @('^reports/authenticationMethods/userRegistrationDetails/u1$', @{ methodsRegistered = @('mobilePhone') })
        )
        Test-MPAIGOV1074 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'guest; no phishing-resistant method registered' }
    }

    It 'skips when registration details cannot be read and nothing else is wrong' {
        Set-AIGovGraphRoute @(
            , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; displayName = 'Blueprint one' }))
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @())
            , @('^applications/b1/microsoft\.graph\.agentIdentityBlueprint/owners$', @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1' }))
            , @('^users/u1$', @{ id = 'u1'; userPrincipalName = '<owner UPN>'; accountEnabled = $true; userType = 'Member' })
            , @('^reports/authenticationMethods/userRegistrationDetails/u1$', 'throw:500 boom')
        )
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*authentication methods of <owner UPN>\.$' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1074 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentityBlueprint\.Read\.All' }
    }
}
