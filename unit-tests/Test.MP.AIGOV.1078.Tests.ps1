BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1078.ps1"
    $script:GraphAppId = '00000003-0000-0000-c000-000000000000'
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
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $Result -match 'Files\.Read\.All' }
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

    It 'fails High for an unapproved grant' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals/microsoft\.graph\.agentIdentityBlueprintPrincipal$', @(@{ id = 'p1'; displayName = 'Principal one'; appId = 'a1' }))
            , @('^servicePrincipals/p1/appRoleAssignments$', @(@{ appRoleId = 'role1'; resourceId = 'res1' }))
            , @('^servicePrincipals/p1/oauth2PermissionGrants$', @(@{ resourceId = 'res1'; scope = ' User.Read Mail.Read'; consentType = 'AllPrincipals' }))
            , @('^servicePrincipals/res1$', @{ id = 'res1'; displayName = 'Microsoft Graph'; appRoles = @(@{ id = 'role1'; value = 'Files.Read.All' }) })
        )
        Test-MPAIGOV1078 -ApprovedGrants '*|Microsoft Graph|User.Read' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Severity -eq 'High' -and $Result -match 'Mail\.Read' }
    }

    It 'skips NotAuthorized on 403' {
        Set-AIGovGraphRoute @(
            , @('.', 'throw:403 Forbidden')
        )
        Test-MPAIGOV1078 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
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
