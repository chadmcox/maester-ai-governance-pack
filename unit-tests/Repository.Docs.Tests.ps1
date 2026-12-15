BeforeAll {
    $script:RepoRoot = Split-Path $PSScriptRoot -Parent
}

Describe 'Repository workflow' {
    It 'pins every action to a commit SHA and limits the job run time' {
        $Workflow = Get-Content (Join-Path $RepoRoot '.github/workflows/test-pack.yml') -Raw
        $Uses = @([regex]::Matches($Workflow, '(?m)^\s*(?:-\s+)?uses:\s*(\S+)') | ForEach-Object { $_.Groups[1].Value })
        $Uses.Count | Should -BeGreaterThan 0
        @($Uses | Where-Object { $_ -notmatch '@[0-9a-f]{40}$' }) | Should -BeNullOrEmpty
        $Workflow | Should -Match '(?m)^\s+timeout-minutes:\s*\d+'
    }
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

    It 'states check, connection and setting counts that match the test files' {
        $Readme = Get-Content (Join-Path $RepoRoot 'README.md') -Raw
        $Sources = @(Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1' | ForEach-Object { Get-Content $_.FullName -Raw })
        $GraphOnly = @($Sources | Where-Object { $_ -match "\bService\s*=\s*'Graph'" }).Count
        $WithSetting = @($Sources | Where-Object { $_ -match "Setting\s*=\s*'AIGOV\." }).Count
        $Readme | Should -Match "All $($Sources.Count) checks are Preview"
        $Readme | Should -Match "all $($Sources.Count) check functions"
        $Readme | Should -Match "$GraphOnly tests need only Microsoft Graph\. $($Sources.Count - $GraphOnly) tests reach other services"
        $Readme | Should -Match "\*\*Settings\.\*\* $WithSetting tests read"
    }

    It 'lists in the README settings table every check that reads each setting' {
        $Readme = Get-Content (Join-Path $RepoRoot 'README.md') -Raw
        $Read = @{}
        foreach ($File in Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1') {
            foreach ($Match in [regex]::Matches((Get-Content $File.FullName -Raw), "Setting\s*=\s*'(AIGOV\.\w+)'")) {
                $Read[$Match.Groups[1].Value] += @($File.BaseName -replace '^Test\.', '')
            }
        }
        $Wrong = @(
            foreach ($Setting in $Read.Keys) {
                $Row = [regex]::Match($Readme, "(?m)^\| ``$([regex]::Escape($Setting))``.*$").Value
                $Listed = @([regex]::Matches(($Row -split '\|')[-2], 'MP\.AIGOV\.\d+') | ForEach-Object Value | Sort-Object)
                if (($Listed -join ',') -ne (@($Read[$Setting] | Sort-Object) -join ',')) { $Setting }
            }
        )
        $Wrong | Should -BeNullOrEmpty
    }

    It 'gives every check one complete catalog row with permissions and a Learn link' {
        $Path = Join-Path $RepoRoot 'catalog.csv'
        $Rows = @(Import-Csv $Path)
        $Expected = @(Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.*.ps1' | ForEach-Object { $_.BaseName -replace '^Test\.', '' })
        Compare-Object ($Expected | Sort-Object) ($Rows.Id | Sort-Object) | Should -BeNullOrEmpty
        # An unquoted comma shifts every later column, so check the columns that would move.
        @($Rows | Where-Object { $_.Reference -notmatch '^https://learn\.microsoft\.com/\S+$' } | ForEach-Object Id) | Should -BeNullOrEmpty
        @($Rows | Where-Object { [string]::IsNullOrWhiteSpace($_.Scopes) } | ForEach-Object Id) | Should -BeNullOrEmpty
        @($Rows | Where-Object { $_.Service -notmatch '^(Graph|Azure|SharePointOnline|SecurityCompliance|ExchangeOnline)(, (Graph|Azure|SecurityCompliance))?$' } | ForEach-Object Id) | Should -BeNullOrEmpty
        @($Rows | Where-Object { $_.Reference -match '/graph/api/copilotadmin-|copilotpackages-get$' } | ForEach-Object Id) | Should -BeNullOrEmpty
    }

    It 'documents every manifest setting in the README settings table' {
        $Readme = Get-Content (Join-Path $RepoRoot 'README.md') -Raw
        $Manifest = Get-Content (Join-Path $RepoRoot 'pack/maester-pack.json') -Raw | ConvertFrom-Json
        $Documented = @([regex]::Matches($Readme, '(?m)^\| `(AIGOV\.[^`]+)` \|') | ForEach-Object { $_.Groups[1].Value })
        Compare-Object ($Manifest.Settings.PSObject.Properties.Name | Sort-Object) ($Documented | Sort-Object) | Should -BeNullOrEmpty
    }
}
