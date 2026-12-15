BeforeAll {
    $script:RepoRoot = Split-Path $PSScriptRoot -Parent
}

Describe 'Repository documentation' {
    It 'keeps local file links and check-detail anchors valid in every Markdown file' {
        $Broken = @(
            foreach ($File in Get-ChildItem $RepoRoot -Recurse -Filter *.md) {
                $Text = Get-Content $File.FullName -Raw
                foreach ($Match in [regex]::Matches($Text, '\[[^\]]*\]\((?<target>[^\s\)]+)(?:\s+"[^"]*")?\)')) {
                    $Target = $Match.Groups['target'].Value
                    if ($Target -match '^https://github\.com/chadmcox/maester-ai-governance-pack/blob/main/') {
                        $Target = $Target -replace '^https://github\.com/chadmcox/maester-ai-governance-pack/blob/main/', ''
                        $Base = $RepoRoot
                    } elseif ($Target -match '^[a-z][a-z0-9+.-]*:') {
                        continue
                    } else {
                        $Base = $File.DirectoryName
                    }
                    $Parts = $Target -split '#', 2
                    $Path = if ($Parts[0]) { Join-Path $Base ([uri]::UnescapeDataString($Parts[0])) } else { $File.FullName }
                    if (-not (Test-Path -LiteralPath $Path)) {
                        "$($File.Name): missing $Target"
                        continue
                    }
                    if ($Parts.Count -lt 2 -or -not $Parts[1] -or [IO.Path]::GetExtension($Path) -ne '.md') { continue }
                    $Content = Get-Content -LiteralPath $Path -Raw
                    $Anchors = @(
                        foreach ($Anchor in [regex]::Matches($Content, '<a\s+(?:id|name)="([^"]+)"')) { $Anchor.Groups[1].Value }
                        foreach ($Heading in [regex]::Matches($Content, '(?m)^#{1,6}\s+(.+?)\s*#*\r?$')) {
                            ($Heading.Groups[1].Value.ToLowerInvariant() -replace '[^\p{L}\p{N}_\-\s]', '') -replace '\s', '-'
                        }
                    )
                    if ([uri]::UnescapeDataString($Parts[1]) -notin $Anchors) { "$($File.Name): missing anchor $Target" }
                }
            }
        )
        $Broken | Should -BeNullOrEmpty
    }

    It 'lists every installed check exactly once in the README test table' {
        $Readme = Get-Content (Join-Path $RepoRoot 'README.md') -Raw
        $Table = ($Readme -split '\*\*Manual controls\.\*\*', 2)[0]
        $Documented = @([regex]::Matches($Table, '(?m)^\| (MP\.AIGOV\.\d+) \|') | ForEach-Object { $_.Groups[1].Value })
        $Expected = @(Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1' | ForEach-Object { $_.BaseName -replace '^Test\.', '' })
        $Documented.Count | Should -Be $Expected.Count
        Compare-Object ($Expected | Sort-Object) ($Documented | Sort-Object) | Should -BeNullOrEmpty
    }

    It 'documents every manifest setting in the README settings table' {
        $Readme = Get-Content (Join-Path $RepoRoot 'README.md') -Raw
        $Manifest = Get-Content (Join-Path $RepoRoot 'pack/maester-pack.json') -Raw | ConvertFrom-Json
        $Documented = @([regex]::Matches($Readme, '(?m)^\| `(AIGOV\.[^`]+)` \|') | ForEach-Object { $_.Groups[1].Value })
        Compare-Object ($Manifest.Settings.PSObject.Properties.Name | Sort-Object) ($Documented | Sort-Object) | Should -BeNullOrEmpty
    }

    It 'declares permissions as Maester reads them (issue #133)' {
        $Bad = @(
            foreach ($File in Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1') {
                $Line = [regex]::Match((Get-Content $File.FullName -Raw), '(?m)^\s*Permission\s*=.*$').Value
                foreach ($Match in [regex]::Matches($Line, "'([^']*)'")) {
                    $Element = $Match.Groups[1].Value
                    # '|' joins alternatives, so it is only used spaced, between a small set of real ones.
                    if ($Element -match '\S\||\|\S') { "$($File.Name): '$Element'" }
                    foreach ($Part in $Element -split ' \| ') {
                        if ($Part -like 'Graph:*' -and $Part -notmatch '^Graph:(Scope|DelegatedScope|ApplicationScope|Role):') { "$($File.Name): '$Part'" }
                    }
                }
            }
        )
        $Bad | Should -BeNullOrEmpty
    }

    It 'binds every setting a check reads to a manifest entry with the same default (issue #100)' {
        $Manifest = Get-Content (Join-Path $RepoRoot 'pack/maester-pack.json') -Raw | ConvertFrom-Json
        $Bad = @(
            foreach ($File in Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1') {
                $Ast = [System.Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$null, [ref]$null)
                foreach ($Parameter in $Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.ParameterAst] }, $true)) {
                    $Attribute = $Parameter.Attributes | Where-Object { $_.TypeName.Name -eq 'MaesterParameter' } | Select-Object -First 1
                    if (-not $Attribute) { continue }
                    $Name = ($Attribute.NamedArguments | Where-Object ArgumentName -EQ 'Setting').Argument.Value
                    $Setting = $Manifest.Settings.PSObject.Properties[$Name]
                    if (-not $Setting) { "$($File.Name): $Name is not in the manifest"; continue }
                    if ($null -eq $Parameter.DefaultValue) { continue }
                    $Code = & ([scriptblock]::Create($Parameter.DefaultValue.Extent.Text))
                    if ((@($Code) -join '|') -ne (@($Setting.Value.Default) -join '|')) { "$($File.Name): default of $Name differs" }
                }
            }
        )
        $Bad | Should -BeNullOrEmpty
    }
}
