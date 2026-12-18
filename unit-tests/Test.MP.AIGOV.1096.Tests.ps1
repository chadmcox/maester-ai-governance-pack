BeforeAll {
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownTable.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovUtcDate.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1096.ps1"

    # Invoke-MgGraphRequest belongs to Microsoft.Graph.Authentication, which the unit test run doesn't load.
    function Invoke-MgGraphRequest { [CmdletBinding()] param([string]$Method, [string]$Uri, [hashtable]$Headers) }

    function New-CimdIdentity([string]$Name, [string]$Url, $Enabled = $true) {
        @{ id = "id-$Name"; displayName = $Name; accountEnabled = $Enabled; clientIdMetadataDocumentUrl = $Url; createdDateTime = '2026-12-01T08:00:00Z' }
    }
}

Describe 'Test-MPAIGOV1096' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'lists CIMD-backed agent identities with $count=true and ConsistencyLevel: eventual, as Learn requires' {
        Mock Invoke-MgGraphRequest { @{ value = @() } }
        Test-MPAIGOV1096 | Should -Be $true
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'GET' -and $Headers.ConsistencyLevel -eq 'eventual' -and
            $Uri -like '/beta/servicePrincipals/microsoft.graph.agentIdentity?*' -and
            $Uri -match '\$filter=hasClientIdMetadataDocument eq true' -and $Uri -match '\$count=true' -and
            $Uri -match '\$select=id,displayName,accountEnabled,clientIdMetadataDocumentUrl,createdDateTime'
        }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'No enabled agent identity is backed by a Client ID Metadata Document' }
    }

    It 'passes when every enabled CIMD client is approved, ignoring case and a trailing slash' {
        Mock Invoke-MgGraphRequest { @{ value = @((New-CimdIdentity 'Claude Code' 'https://claude.ai/oauth/claude-code-client-metadata')) } }
        Test-MPAIGOV1096 -ApprovedClientUrls @(' HTTPS://Claude.ai/oauth/claude-code-client-metadata/ ') | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -cmatch '^Well done\. All 1 enabled CIMD-backed agent identit\(ies\) are on the approved list\.$' }
    }

    It 'fails Medium for an enabled CIMD client whose URL is not approved, and escapes the name' {
        Mock Invoke-MgGraphRequest { @{ value = @(
                    (New-CimdIdentity 'Approved client' 'https://client.contoso.com/oauth/client-metadata.json')
                    (New-CimdIdentity 'Look | alike' 'https://client.contoso.com:8443/oauth/client-metadata.json')
                    (New-CimdIdentity 'Unknown' 'https://evil.example/cimd.json' $null)
                ) } }
        Test-MPAIGOV1096 -ApprovedClientUrls 'https://client.contoso.com/oauth/client-metadata.json' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -match 'Found 2 enabled CIMD-backed' -and
            $Result -match 'Look &#124; alike' -and $Result -match 'https://client\.contoso\.com:8443/oauth/client-metadata\.json' -and
            $Result -match 'https://evil\.example/cimd\.json' -and $Result -match '2026-12-01' -and
            $Result -notmatch 'Approved client' -and $Result -match '1 of 3 enabled CIMD-backed agent identit\(ies\) are on the approved list'
        }
    }

    It 'reports disabled CIMD clients for information only, even with no approved list' {
        Mock Invoke-MgGraphRequest { @{ value = @((New-CimdIdentity 'Old client' 'https://old.example/cimd.json' $false)) } }
        Test-MPAIGOV1096 | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Result -match 'No enabled agent identity' -and
            $Result -match 'For information: 1 disabled' -and $Result -match 'Old client' -and $Result -match 'https://old\.example/cimd\.json'
        }
    }

    It 'does not count a disabled unapproved CIMD client as a finding' {
        Mock Invoke-MgGraphRequest { @{ value = @(
                    (New-CimdIdentity 'Live client' 'https://ok.example/cimd.json')
                    (New-CimdIdentity 'Old client' 'https://old.example/cimd.json' $false)
                ) } }
        Test-MPAIGOV1096 -ApprovedClientUrls 'https://ok.example/cimd.json' | Should -Be $true
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'All 1 enabled' -and $Result -match 'For information: 1 disabled' }
    }

    It 'skips and lists the enabled CIMD clients when no approved list is set' {
        Mock Invoke-MgGraphRequest { @{ value = @(
                    (New-CimdIdentity 'Claude' 'https://claude.ai/oauth/mcp-oauth-client-metadata')
                    (New-CimdIdentity 'Old client' 'https://old.example/cimd.json' $false)
                ) } }
        Test-MPAIGOV1096 -ApprovedClientUrls @('', ' ') | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -match 'No approved list is set, so 1 enabled' -and
            $SkippedCustomReason -match 'Claude \(https://claude\.ai/oauth/mcp-oauth-client-metadata\)' -and
            $SkippedCustomReason -match 'AIGOV\.ApprovedCimdClientUrls' -and $SkippedCustomReason -notmatch 'Old client'
        }
    }

    It 'follows @odata.nextLink and sends the header on every page' {
        $script:Calls = 0
        Mock Invoke-MgGraphRequest {
            $script:Calls++
            if ($script:Calls -eq 1) { @{ value = @((New-CimdIdentity 'A' 'https://a.example/cimd.json')); '@odata.nextLink' = 'https://graph.microsoft.com/beta/servicePrincipals/microsoft.graph.agentIdentity?$skiptoken=x' } }
            else { @{ value = @((New-CimdIdentity 'B' 'https://b.example/cimd.json')) } }
        }
        Test-MPAIGOV1096 -ApprovedClientUrls 'https://a.example/cimd.json' | Should -Be $false
        Should -Invoke Invoke-MgGraphRequest -Times 2 -Exactly -ParameterFilter { $Headers.ConsistencyLevel -eq 'eventual' }
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Uri -match 'skiptoken=x' }
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'Found 1 enabled' -and $Result -match 'https://b\.example/cimd\.json' }
    }

    It 'skips as partial, not pass, when it stops after 500 pages with no enabled CIMD client' {
        Mock Invoke-MgGraphRequest { @{ value = @(); '@odata.nextLink' = 'https://graph.microsoft.com/beta/servicePrincipals/microsoft.graph.agentIdentity?$skiptoken=more' } }
        Test-MPAIGOV1096 | Should -BeNullOrEmpty
        Should -Invoke Invoke-MgGraphRequest -Times 500 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq "Partial check: no enabled CIMD-backed agent identity was found in the first 500 pages, but the rest weren't read."
        }
    }

    It 'skips as partial, not pass, when it stops after 500 pages and every client read is approved' {
        Mock Invoke-MgGraphRequest { @{ value = @((New-CimdIdentity 'A' 'https://a.example/cimd.json')); '@odata.nextLink' = 'https://graph.microsoft.com/beta/servicePrincipals/microsoft.graph.agentIdentity?$skiptoken=more' } }
        Test-MPAIGOV1096 -ApprovedClientUrls 'https://a.example/cimd.json' | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -ceq 'Partial check: all 500 enabled CIMD-backed agent identit(ies) read are approved, but only the first 500 pages were read.'
        }
    }

    It 'still fails after 500 pages, and says the rest were not read' {
        Mock Invoke-MgGraphRequest { @{ value = @((New-CimdIdentity 'B' 'https://b.example/cimd.json')); '@odata.nextLink' = 'https://graph.microsoft.com/beta/servicePrincipals/microsoft.graph.agentIdentity?$skiptoken=more' } }
        Test-MPAIGOV1096 -ApprovedClientUrls 'https://a.example/cimd.json' | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $Severity -eq 'Medium' -and $Result -cmatch '^Found 500 enabled CIMD-backed' -and $Result -cmatch "Stopped after 500 pages of agent identities; the rest weren't read and aren't reflected in this result\.$"
        }
    }

    It 'skips as not authorized on a 403' {
        Mock Invoke-MgGraphRequest { throw 'Response status code does not indicate success: Forbidden (Forbidden).' }
        Test-MPAIGOV1096 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' -and $Result -match 'AgentIdentity\.Read\.All' }
    }

    It 'skips with an error and a reason when Graph rejects the filter (400)' {
        Mock Invoke-MgGraphRequest { throw 'Response status code does not indicate success: BadRequest (Bad Request).' }
        Test-MPAIGOV1096 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $Result -match 'rejected the query' -and $Result -match 'preview' -and $Result -match 'BadRequest'
        }
    }

    It 'skips with the error on any other failure' {
        Mock Invoke-MgGraphRequest { throw 'Response status code does not indicate success: InternalServerError (Internal Server Error).' }
        Test-MPAIGOV1096 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $SkippedBecause -eq 'Error' -and $SkippedError }
    }
}
