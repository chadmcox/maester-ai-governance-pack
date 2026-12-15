function Get-AIGovMcpTool {
    <#
    .SYNOPSIS
    Returns one row per MCP tool defined in a Copilot catalog package.
    .DESCRIPTION
    Reads GET /copilot/admin/catalog/packages/{id} for each piped package and parses every
    AgentConnectors element definition (a JSON string) for
    toolSource.remoteMcpServer.mcpToolDescription.tools, the same path MP.AIGOV.1008, 1011 and 1016
    read. Each tool row carries PackageId, PackageName, ServerUrl, ToolName, Description,
    AuthType, InputSchema, Annotations and Failed = $false.

    A package whose detail call fails, whose definition can't be parsed, or whose remote server
    has no tool definitions yields a row with Failed = $true, so missing metadata is not a pass.
    .EXAMPLE
    $Packages | Get-AIGovMcpTool | Where-Object { -not $_.Failed }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        $Package
    )

    process {
        $PackageId = [string]$Package.id
        if ([string]::IsNullOrWhiteSpace($PackageId)) { return }
        $PackageName = [string]$Package.displayName

        try {
            $Detail = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "copilot/admin/catalog/packages/$PackageId"
        } catch {
            Write-Verbose "Could not read package $PackageId`: $($_.Exception.Message)"
            $Package | Select-Object @{ n = 'PackageId'; e = { $PackageId } }, @{ n = 'PackageName'; e = { $PackageName } }, @{ n = 'Failed'; e = { $true } }
            return
        }

        $Definitions = @(
            $Detail.elementDetails |
                Where-Object { $_.elementType -eq 'AgentConnectors' } |
                ForEach-Object { @($_.elements) } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_.definition) }
        )

        $Recognised = $false
        foreach ($Element in $Definitions) {
            try {
                $Parsed = $Element.definition | ConvertFrom-Json -ErrorAction Stop
                $Server = $Parsed.toolSource.remoteMcpServer
                if ($null -ne $Parsed.toolSource -and ($null -ne $Server -or $Package.elementTypes -notcontains 'MCPServers')) { $Recognised = $true }
            } catch {
                $Recognised = $true  # reported as a failed row below
                Write-Verbose "Could not parse an AgentConnectors definition for package $PackageId`: $_"
                $Package | Select-Object @{ n = 'PackageId'; e = { $PackageId } }, @{ n = 'PackageName'; e = { $PackageName } }, @{ n = 'Failed'; e = { $true } }
                continue
            }

            if ($null -ne $Server -and $null -eq $Server.mcpToolDescription.tools) {
                $Package | Select-Object @{ n = 'PackageId'; e = { $PackageId } }, @{ n = 'PackageName'; e = { $PackageName } },
                    @{ n = 'Failed'; e = { $true } }, @{ n = 'FailureReason'; e = { 'ToolDefinitionsUnavailable' } }
                continue
            }

            @($Server.mcpToolDescription.tools) | Where-Object { $null -ne $_ } | Select-Object `
                @{ n = 'PackageId'; e = { $PackageId } },
                @{ n = 'PackageName'; e = { $PackageName } },
                @{ n = 'ServerUrl'; e = { [string]$Server.mcpServerUrl } },
                @{ n = 'AuthType'; e = { [string]$Server.authorization.type } },
                @{ n = 'ToolName'; e = { [string]$_.name } },
                @{ n = 'Description'; e = { [string]$_.description } },
                @{ n = 'InputSchema'; e = { $_.inputSchema } },
                @{ n = 'Annotations'; e = { $_.annotations } },
                @{ n = 'Failed'; e = { $false } }
        }

        if (-not $Recognised) {
            # Nothing readable: report it, so callers don't treat the package as having no tools.
            $Package | Select-Object @{ n = 'PackageId'; e = { $PackageId } }, @{ n = 'PackageName'; e = { $PackageName } },
                @{ n = 'Failed'; e = { $true } }, @{ n = 'FailureReason'; e = { 'DefinitionUnreadable' } }
        }
    }
}
