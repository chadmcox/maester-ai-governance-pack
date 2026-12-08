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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'skips as partial, not pass, when one source cannot be read' {
        Set-RetiredRoute -Extra @(, @('agentUser', 'throw:403 Forbidden'))
        Test-MPAIGOV1071 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match '^Partial check.*agent user list'
        }
    }
}
