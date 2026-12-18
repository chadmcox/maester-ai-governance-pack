# Dev-only Pester unit tests for Test-MPAIGOV1102. Not part of the installable pack.

BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovApproved.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1102.ps1"

    $script:ChannelApi = [pscustomobject]@{ id = 'api-sp'; appId = '6f46e6ed-07bf-4616-80f0-47546850f654'; displayName = 'Microsoft Copilot Studio Agent as MCP channel' }
    function New-Grant([string]$Client, [string]$Scope, [string]$ConsentType = 'Principal', [string]$User = 'u1') {
        [pscustomobject]@{ clientId = $Client; consentType = $ConsentType; principalId = if ($ConsentType -eq 'Principal') { $User } else { $null }; scope = $Scope }
    }
    function New-Client([string]$Id, [string]$AppId, [string]$Name) { [pscustomobject]@{ id = $Id; appId = $AppId; displayName = $Name } }
}

Describe 'Test-MPAIGOV1102' {
    BeforeEach { Mock Add-MtTestResultDetail { } }

    It 'reads the channel API by app ID and its grants by resource ID' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi), "^appId eq '6f46e6ed-07bf-4616-80f0-47546850f654'$")
            , @('^oauth2PermissionGrants$', @(), "^resourceId eq 'api-sp'$")
        )
        Test-MPAIGOV1102 | Should -BeTrue
        Should -Invoke Invoke-MtGraphRequest -Times 1 -ParameterFilter { [string]$RelativeUri[0] -eq 'oauth2PermissionGrants' -and $ApiVersion -eq 'v1.0' }
    }

    It 'passes when the channel API has no service principal in the tenant' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals$', @()))
        Test-MPAIGOV1102 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'has no service principal' }
        Should -Invoke Invoke-MtGraphRequest -Times 0 -ParameterFilter { [string]$RelativeUri[0] -eq 'oauth2PermissionGrants' }
    }

    It 'passes when no grant holds an MCP or A2A permission' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', @((New-Grant 'c1' 'openid offline_access')))
        )
        Test-MPAIGOV1102 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No client app has been granted' }
    }

    It 'skips and lists the client apps when no approved list is set' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', @((New-Grant 'c1' 'MCS.InvokeAsMCP offline_access')))
            , @('^servicePrincipals/c1$', (New-Client 'c1' 'app-1' 'VS Code MCP client'))
        )
        Test-MPAIGOV1102 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'No approved list' -and $Result -match 'VS Code MCP client \| app-1 \| MCP'
        }
    }

    It 'fails Medium for an unapproved client and shows protocols and consent' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', @(
                    (New-Grant 'c1' 'MCS.InvokeAsMCP' 'Principal' 'u1'),
                    (New-Grant 'c1' 'MCS.InvokeAsA2A MCS.InvokeAsMCP' 'Principal' 'u2'),
                    (New-Grant 'c2' 'MCS.InvokeAsA2A' 'AllPrincipals')
                ))
            , @('^servicePrincipals/c1$', (New-Client 'c1' 'app-1' 'Partner agent host'))
            , @('^servicePrincipals/c2$', (New-Client 'c2' 'app-2' 'Approved orchestrator'))
        )
        Test-MPAIGOV1102 -ApprovedClients 'app-2' | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 1 of 2' -and
            $Result -match 'Partner agent host \| app-1 \| A2A, MCP \| 2 user\(s\) for themselves' -and $Result -notmatch 'Approved orchestrator'
        }
    }

    It 'passes when every client is approved, with wildcards' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', @((New-Grant 'c2' 'MCS.InvokeAsA2A' 'AllPrincipals')))
            , @('^servicePrincipals/c2$', (New-Client 'c2' 'app-2' 'Approved orchestrator'))
        )
        Test-MPAIGOV1102 -ApprovedClients 'app-*' | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Well done. All 1 client app' }
    }

    It 'skips as partial when a client app cannot be read and nothing else is found' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', @((New-Grant 'c1' 'MCS.InvokeAsMCP'), (New-Grant 'c2' 'MCS.InvokeAsA2A' 'AllPrincipals')))
            , @('^servicePrincipals/c1$', 'throw:404 Not Found')
            , @('^servicePrincipals/c2$', (New-Client 'c2' 'app-2' 'Approved orchestrator'))
        )
        Test-MPAIGOV1102 -ApprovedClients 'app-2' | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'Partial check' -and $SkippedCustomReason -match 'c1' }
    }

    It 'still fails, and names the unread client, when another client is unapproved' {
        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', @((New-Grant 'c1' 'MCS.InvokeAsMCP'), (New-Grant 'c2' 'MCS.InvokeAsA2A' 'AllPrincipals')))
            , @('^servicePrincipals/c1$', 'throw:404 Not Found')
            , @('^servicePrincipals/c2$', (New-Client 'c2' 'app-2' 'Unknown orchestrator'))
        )
        Test-MPAIGOV1102 -ApprovedClients 'app-9' | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'admin, for all users' -and $Result -match "Couldn't read the client app of 1"
        }
    }

    It 'skips with NotAuthorized on a 403 and with Error on another failure' {
        Set-AIGovGraphRoute @(, @('^servicePrincipals$', 'throw:403 Forbidden'))
        Test-MPAIGOV1102 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }

        Set-AIGovGraphRoute @(
            , @('^servicePrincipals$', @($ChannelApi))
            , @('^oauth2PermissionGrants$', 'throw:503 Service unavailable')
        )
        Test-MPAIGOV1102 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }
}
