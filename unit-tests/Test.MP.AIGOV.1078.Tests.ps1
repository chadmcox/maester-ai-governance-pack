BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1078.ps1"
    $script:GraphAppId = '00000003-0000-0000-c000-000000000000'

    # Two blueprint principals: p1 has one delegated grant for one user, p2 has none. Extra routes come first and win.
    function Set-GrantRoute([object[]]$Extra = @()) {
        Set-AIGovGraphRoute ($Extra + @(
                , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }, @{ id = 'p2'; displayName = 'Principal two'; appId = 'a2' }))
                , @('^servicePrincipals/p1/appRoleAssignments$', @())
                , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = 'User.Read'; consentType = 'Principal' }))
                , @('^servicePrincipals/p2/', @())
                , @('^servicePrincipals/res1$', @{ id = 'res1'; appId = $script:GraphAppId; displayName = 'Microsoft Graph' })
            ))
    }
}

Describe 'Test-MPAIGOV1078' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'skips and lists the grants when no approved list is set' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @(@{ appRoleId = 'role1'; resourceId = 'res1' }))
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = ' User.Read Mail.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; displayName = 'Microsoft Graph'; appRoles = @(@{ id = 'role1'; value = 'Files.Read.All' }) })
        )
        Test-MPAIGOV1078 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^No approved list is set' -and $Result -match 'Files\.Read\.All' }
    }

    It 'passes when every grant is approved' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @(@{ appRoleId = 'role1'; resourceId = 'res1' }))
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = ' User.Read Mail.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; displayName = 'Microsoft Graph'; appRoles = @(@{ id = 'role1'; value = 'Files.Read.All' }) })
        )
        Test-MPAIGOV1078 -ApprovedGrants 'a1|Microsoft Graph|*' | Should -Be $true
    }

    It 'passes and counts the principals when every grant is approved by app ID' {
        Set-GrantRoute
        Test-MPAIGOV1078 -ApprovedGrants "a1|$GraphAppId|User.Read" | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -ceq 'Well done. All 1 grant(s) on 2 agent identity blueprint principal(s) are approved.' }
    }

    It 'skips as partial when the grants of a principal cannot be read' {
        Set-GrantRoute -Extra @(, @('^servicePrincipals/p2/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1078 -ApprovedGrants "a1|$GraphAppId|User.Read" | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -cmatch '^Partial check: .*grants of Principal two\.$' }
    }

    It 'still fails when another principal cannot be read, and labels a one-user grant' {
        Set-GrantRoute -Extra @(, @('^servicePrincipals/p2/', 'throw:503 Service Unavailable'))
        Test-MPAIGOV1078 -ApprovedGrants 'a9|*|*' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'High' -and $Result -cmatch '^Found 1 of 1 grant\(s\)' -and $Result -cmatch '\| Delegated \(one user\) \| User\.Read \|' -and
            $Result -cmatch "Couldn't read: grants of Principal two\. These aren't reflected in this result\.$"
        }
    }

    It 'skips with an error when the principals fail for another reason' {
        Set-AIGovGraphRoute @(, @('.', 'throw:500 Internal Server Error'))
        Test-MPAIGOV1078 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $null -ne $SkippedError }
    }

    It 'fails High for an unapproved grant' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @(@{ appRoleId = 'role1'; resourceId = 'res1' }))
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = ' User.Read Mail.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; displayName = 'Microsoft Graph'; appRoles = @(@{ id = 'role1'; value = 'Files.Read.All' }) })
        )
        Test-MPAIGOV1078 -ApprovedGrants '*|Microsoft Graph|User.Read' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -cmatch '^Found 2 of 3 grant\(s\)' -and $Result -match 'Mail\.Read' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1078 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -cmatch 'AgentIdentityBlueprintPrincipal\.Read\.All' }
    }

    It 'approves on the resource app ID without a warning (issue #96)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @())
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = 'User.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; appId = $GraphAppId; displayName = 'Microsoft Graph' })
        )
        Test-MPAIGOV1078 -ApprovedGrants "a1|$GraphAppId|User.Read" | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -notmatch 'Warning' }
    }

    It 'warns when a grant is approved only by resource display name (issue #96)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @())
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = 'User.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; appId = $GraphAppId; displayName = 'Microsoft Graph' })
        )
        Test-MPAIGOV1078 -ApprovedGrants 'a1|Microsoft Graph|User.Read' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'approved by resource display name' }
    }

    It 'does not let an app named like an approved app ID match it (issue #96)' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @())
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = 'User.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; appId = '11111111-1111-1111-1111-111111111111'; displayName = $GraphAppId })
        )
        Test-MPAIGOV1078 -ApprovedGrants "a1|$GraphAppId|User.Read" | Should -Be $false
    }
}
