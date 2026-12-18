BeforeAll {
    . "$PSScriptRoot/Support/Set-AIGovGraphRoute.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovCatalogPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovPackageUserAccessible.ps1"
    . "$PSScriptRoot/../pack/helpers/Test-AIGovCustomPackage.ps1"
    . "$PSScriptRoot/../pack/helpers/Get-AIGovPackageKind.ps1"
    . "$PSScriptRoot/../pack/helpers/ConvertTo-AIGovMarkdownCell.ps1"
    . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.1007.ps1"

    $script:Agent = @{ id = 'p1'; displayName = 'Agent'; type = 'firstParty'; elementTypes = @('DeclarativeCopilots'); availableTo = 'allowedForAll' }
    $script:Both = @{ id = 'p2'; displayName = 'Agent with skill'; type = 'firstParty'; elementTypes = @('DeclarativeCopilots', 'AgentSkills'); availableTo = 'allowedForAll' }
    $script:ToolOnly = @{ id = 'p3'; displayName = 'Our MCP server'; type = 'lob'; elementTypes = @('AgentConnectors'); availableTo = 'allowedForAll' }

    function Set-CatalogRoute([object]$Tools) {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', $Tools, 'AgentConnectors.*AgentSkills')
            , @('^copilot/admin/catalog/packages$', @($Agent, $Both))
        )
    }
}

Describe 'Get-AIGovCatalogPackage' {
    It 'returns tool-only packages and each package once' {
        Set-CatalogRoute -Tools @($Both, $ToolOnly)
        @(Get-AIGovCatalogPackage -Select 'id').id | Should -Be @('p1', 'p2', 'p3')
    }

    It 'throws when the tool list cannot be read' {
        Set-CatalogRoute -Tools 'throw:403 Forbidden'
        { Get-AIGovCatalogPackage -Select 'id' } | Should -Throw '*403*'
    }

    It 'throws when the main list cannot be read' {
        Set-AIGovGraphRoute @(
            , @('^copilot/admin/catalog/packages$', @($ToolOnly), 'AgentConnectors')
            , @('^copilot/admin/catalog/packages$', 'throw:503 Service unavailable')
        )
        { Get-AIGovCatalogPackage -Select 'id' } | Should -Throw -ExpectedMessage '*503*'
    }

    It 'asks both lists for the same properties and filters the second to tool element types' {
        Set-CatalogRoute -Tools @()
        $null = Get-AIGovCatalogPackage -Select 'id', 'displayName'
        Should -Invoke Invoke-MtGraphRequest -Times 2 -Exactly -ParameterFilter { $ApiVersion -eq 'v1.0' -and ($Select -join ',') -ceq 'id,displayName' }
        Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $Filter -ceq "elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')" }
    }

    It 'skips null entries and keeps every package that has no id' {
        Set-CatalogRoute -Tools @($null, @{ displayName = 'No id' })
        $Packages = @(Get-AIGovCatalogPackage -Select 'id')
        $Packages.Count | Should -Be 3
        @($Packages | Where-Object { -not $_.id }).Count | Should -Be 1
    }

    It 'lets MP.AIGOV.1007 flag a tool-only package' {
        Mock Add-MtTestResultDetail {}
        Set-CatalogRoute -Tools @($ToolOnly)
        Test-MPAIGOV1007 | Should -Be $false
        Should -Invoke Add-MtTestResultDetail -Times 1 -ParameterFilter { $Result -match 'p3 \| Our MCP server' }
    }
}
