# Regression test for issue #158: Maester shows the manifest's Uses.GraphScopes at install, so every Microsoft
# Graph scope a check declares in its Permission attribute must be listed there too.
BeforeAll {
    $script:RepoRoot = Split-Path $PSScriptRoot -Parent
}

Describe 'Pack manifest Graph scopes' {
    It 'lists every Graph scope a check declares in Uses.GraphScopes' {
        $Manifest = Get-Content (Join-Path $RepoRoot 'pack/maester-pack.json') -Raw | ConvertFrom-Json
        $Declared = @($Manifest.Uses.GraphScopes)
        $Missing = @(
            foreach ($File in Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1') {
                $Line = [regex]::Match((Get-Content $File.FullName -Raw), '(?m)^\s*Permission\s*=.*$').Value
                foreach ($Match in [regex]::Matches($Line, "'([^']*)'")) {
                    $Scopes = @($Match.Groups[1].Value -split ' \| ' |
                            Where-Object { $_ -match '^Graph:(Scope|DelegatedScope|ApplicationScope):' } |
                            ForEach-Object { $_ -replace '^Graph:[A-Za-z]+:', '' })
                    if ($Scopes.Count -eq 0) { continue }
                    # An element with alternatives ('A | B') is satisfied when the manifest lists one of them.
                    if (@($Scopes | Where-Object { $_ -in $Declared }).Count -eq 0) { "$($File.Name): $($Scopes -join ' | ')" }
                }
            }
        )
        $Missing | Should -BeNullOrEmpty
    }

    It 'lists Reports.Read.All, which MP.AIGOV.1088 needs for the Copilot usage report' {
        $Manifest = Get-Content (Join-Path $RepoRoot 'pack/maester-pack.json') -Raw | ConvertFrom-Json
        @($Manifest.Uses.GraphScopes) | Should -Contain 'Reports.Read.All'
    }
}
