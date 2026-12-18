BeforeAll {
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageCatalogSkipMessage.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1071.ps1"

    $script:Future = [datetime]::UtcNow.AddDays(200).ToString('o')

    function Set-RetiredRoute([object[]]$Packages = @(), [object[]]$Identities = @(), [object[]]$Principals = @(), [object[]]$Users = @(), [object[]]$Extra = @()) {
        Set-AIGovGraphRoute ($Extra + @(
                , @('^copilot/admin/catalog/packages$', $Packages)
                , @('^servicePrincipals/microsoft\.graph\.agentIdentity$', $Identities)
                , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', $Principals)
                , @('^users/microsoft\.graph\.agentUser$', $Users)
                , @('appRoleAssignments$', @())
                , @('(transitiveMemberOf|memberOf)$', @())
                , @('oauth2PermissionGrants$', @())
            ))
    }
}

Describe 'Test-MPAIGOV1071' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'passes when blocked packages and disabled identities keep nothing, and ignores enabled ones' {
        Set-RetiredRoute -Packages @(@{ id = 'p1'; displayName = 'Blocked'; isBlocked = $true; availableTo = 'allowedForNone'; deployedTo = 'acquiredForNone' }) `
            -Identities @(@{ id = 'i1'; displayName = 'Off'; accountEnabled = $false }, @{ id = 'i2'; displayName = 'On'; accountEnabled = $true }) `
            -Extra @(, @('^servicePrincipals/i2/', @('throw:should not be read')))
        Test-MPAIGOV1071 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. No blocked package or disabled agent object keeps access (1 disabled agent object(s) checked).' }
    }

    It 'fails Low for a blocked package that is still available' {
        Set-RetiredRoute -Packages @(@{ id = 'p1'; displayName = 'Old agent'; isBlocked = $true; availableTo = 'allowedForAll'; deployedTo = 'acquiredForNone' })
        Test-MPAIGOV1071 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -match 'Old agent \| Blocked package \| Low \| availableTo allowedForAll'
        }
    }

    It 'fails Medium for a disabled identity, blueprint principal and agent user that keep access' {
        Set-RetiredRoute -Identities @(@{ id = 'i1'; displayName = 'Old identity'; accountEnabled = $false }) `
            -Principals @(@{ id = 'bp1'; displayName = 'Old blueprint'; appId = 'app1'; accountEnabled = $false }) `
            -Users @(@{ id = 'u1'; displayName = 'Old user'; accountEnabled = $false }) `
            -Extra @(
                , @('^servicePrincipals/i1/appRoleAssignments$', @(@{ id = 'r1' }))
                , @('^oauth2PermissionGrants$', @(@{ id = 'g1' }), 'principalId eq ''u1''')
                , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; appId = 'app1'; passwordCredentials = @(@{ endDateTime = $Future }); keyCredentials = @() }))
                , @('^applications/b1/federatedIdentityCredentials$', @())
            )
        Test-MPAIGOV1071 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Old identity \(i1\) \| Agent identity \| Medium \| 1 app role' -and
            $Result -match 'Old user \(u1\) \| Agent user \| Medium \| 1 delegated' -and
            $Result -match 'Old blueprint \(bp1\) \| Blueprint principal \| Medium \| 1 unexpired'
        }
    }

    It 'fails for a disabled identity that keeps a group membership' {
        Set-RetiredRoute -Identities @(@{ id = 'i1'; displayName = 'Old identity'; accountEnabled = $false }) `
            -Extra @(, @('^servicePrincipals/i1/microsoft\.graph\.agentIdentity/transitiveMemberOf$', @(@{ '@odata.type' = '#microsoft.graph.group'; id = 'g1' })))
        Test-MPAIGOV1071 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match '1 group or role membership' }
    }

    It 'does not select appId on agent users, which Graph rejects with 400' {
        Set-RetiredRoute
        Test-MPAIGOV1071 | Should -Be $true
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
            $RelativeUri -eq 'users/microsoft.graph.agentUser' -and $Select -contains 'accountEnabled' -and $Select -notcontains 'appId'
        }
    }

    It 'skips NotAuthorized when nothing can be read' {
        Set-AIGovGraphRoute @(, @('.', 'throw:403 Forbidden'))
        Test-MPAIGOV1071 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch "^Couldn't read the Copilot package catalog \(403\)" }
    }

    It 'skips with an error when nothing can be read and a failure is not a 403' {
        Set-AIGovGraphRoute @(
            , @('^copilot/', 'throw:403 Forbidden')
            , @('.', 'throw:500 Internal Server Error')
        )
        Test-MPAIGOV1071 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'still fails when one source cannot be read, and names it' {
        Set-RetiredRoute -Packages @(@{ id = 'p1'; displayName = 'Old agent'; isBlocked = $true; availableTo = 'allowedForSome'; deployedTo = 'acquiredForSome' }) `
            -Extra @(, @('agentUser', 'throw:403 Forbidden'))
        Test-MPAIGOV1071 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Low' -and $Result -cmatch 'availableTo allowedForSome, deployedTo acquiredForSome' -and $Result -cmatch "Couldn't read: agent user list\. These aren't reflected in this result\.$"
        }
    }

    It 'skips as partial when the access of a disabled identity cannot be read' {
        Set-RetiredRoute -Identities @(@{ id = 'i1'; displayName = 'Old identity'; accountEnabled = $false }) `
            -Extra @(, @('^servicePrincipals/i1/appRoleAssignments$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1071 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch "^Partial check: .*access of Old identity \(i1\)\.$" }
    }

    It 'skips as partial when blueprint credentials cannot be read for a disabled blueprint principal' {
        Set-RetiredRoute -Principals @(@{ id = 'bp1'; displayName = 'Old blueprint'; appId = 'app1'; accountEnabled = $false }) `
            -Extra @(, @('^applications/microsoft\.graph\.agentIdentityBlueprint$', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1071 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*blueprint credentials' }
    }

    It 'does not count an expired blueprint secret' {
        $Past = [datetime]::UtcNow.AddDays(-10).ToString('o')
        Set-RetiredRoute -Principals @(@{ id = 'bp1'; displayName = 'Old blueprint'; appId = 'app1'; accountEnabled = $false }) `
            -Extra @(
                , @('^applications/microsoft\.graph\.agentIdentityBlueprint$', @(@{ id = 'b1'; appId = 'app1'; passwordCredentials = @(@{ endDateTime = $Past }); keyCredentials = @() }))
                , @('^applications/b1/federatedIdentityCredentials$', @())
            )
        Test-MPAIGOV1071 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. .*\(1 disabled agent object\(s\) checked\)' }
    }

    It 'skips as partial, not pass, when one source cannot be read' {
        Set-RetiredRoute -Extra @(, @('agentUser', 'throw:403 Forbidden'))
        Test-MPAIGOV1071 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check.*agent user list'
        }
    }
}
