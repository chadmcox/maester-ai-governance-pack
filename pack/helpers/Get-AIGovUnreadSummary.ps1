function Get-AIGovUnreadSummary {
    <#
    .SYNOPSIS
    Counts why MCP packages couldn't be evaluated, as text for a result or skip reason.
    .DESCRIPTION
    Takes one reason per unevaluated package (DetailReadFailed, DynamicToolDiscovery,
    OpenApiConnector or DefinitionUnreadable) and returns each reason that occurred with its count.
    .EXAMPLE
    Get-AIGovUnreadSummary -Reason 'DetailReadFailed', 'OpenApiConnector', 'OpenApiConnector'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string[]]$Reason)

    $Labels = [ordered]@{
        DetailReadFailed     = 'detail read failed'
        DynamicToolDiscovery = 'dynamic tool discovery, no packaged tool list'
        OpenApiConnector     = 'openApiConnector tool source, not read by this check'
        DefinitionUnreadable = 'definition missing or unreadable'
    }
    @(
        foreach ($Key in $Labels.Keys) {
            $Count = @($Reason | Where-Object { $_ -eq $Key }).Count
            if ($Count -gt 0) { "$($Labels[$Key]): $Count" }
        }
    ) -join '; '
}
