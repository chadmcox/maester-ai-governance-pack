function Get-AIGovMcpToolFingerprint {
    <#
    .SYNOPSIS
    Returns a SHA-256 fingerprint of what an MCP tool tells the model about itself.
    .DESCRIPTION
    Hashes the tool's name, description, input schema, annotations, the MCP server's scheme and host, and
    its authorization type, serialized as compact JSON in that order. Any change to the text the model
    reads, to a parameter, to a behavior hint, to where the tool is served from, or to how it
    authenticates changes the fingerprint. Works in Windows PowerShell 5.1 and PowerShell 7.
    .EXAMPLE
    $Tool | Get-AIGovMcpToolFingerprint
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        $Tool
    )

    process {
        # Scheme and host only, so a path or query change on the same server isn't drift.
        $Url = [string]$Tool.ServerUrl
        $Uri = $null
        $Server = if ([uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$Uri)) { "$($Uri.Scheme)://$($Uri.Authority)".ToLowerInvariant() } else { $Url }

        $Json = [ordered]@{
            name        = [string]$Tool.ToolName
            description = [string]$Tool.Description
            inputSchema = $Tool.InputSchema
            annotations = $Tool.Annotations
            server      = $Server
            authType    = [string]$Tool.AuthType
        } | ConvertTo-Json -Depth 20 -Compress

        $Sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $Bytes = $Sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Json))
        } finally {
            $Sha.Dispose()
        }
        ($Bytes | ForEach-Object { $_.ToString('x2') }) -join ''
    }
}
