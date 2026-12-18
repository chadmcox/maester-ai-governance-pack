BeforeAll {
    $script:RepoRoot = Split-Path $PSScriptRoot -Parent
}

Describe 'Check severity' {
    It 'does not declare a fixed Severity in a check that reports another severity (issue #174)' {
        # Maester 3.0.0 takes a result's severity from the run config, then the [MaesterTest] Severity, and only
        # then from Add-MtTestResultDetail -Severity. A check that rates each run must leave the attribute's Severity out.
        $Conflicts = @(
            foreach ($File in Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.MP.AIGOV.*.ps1') {
                $Text = Get-Content $File.FullName -Raw
                $Attribute = [regex]::Match($Text, '(?s)\[MaesterTest\((.*?)\)\]').Groups[1].Value
                $Declared = [regex]::Match($Attribute, "(?m)^\s*Severity\s*=\s*'(\w+)'").Groups[1].Value
                if (-not $Declared) { continue }
                $Reported = @(
                    [regex]::Matches($Text, '-Severity\s+(\S+)') |
                        ForEach-Object { $_.Groups[1].Value.Trim([char[]]"'`"()") } |
                        Select-Object -Unique
                )
                foreach ($Value in $Reported) {
                    if ($Value.StartsWith('$') -or $Value -ne $Declared) { "$($File.Name): declares $Declared, reports $Value" }
                }
            }
        )
        $Conflicts | Should -BeNullOrEmpty
    }

    It 'still reports a severity on every finding of a check without a fixed one' {
        $Missing = @(
            foreach ($File in Get-ChildItem (Join-Path $RepoRoot 'pack/tests') -Filter 'Test.MP.AIGOV.*.ps1') {
                $Text = Get-Content $File.FullName -Raw
                $Attribute = [regex]::Match($Text, '(?s)\[MaesterTest\((.*?)\)\]').Groups[1].Value
                if ($Attribute -match "(?m)^\s*Severity\s*=") { continue }
                if ($Text -notmatch '-Severity\s+\S') { $File.Name }
            }
        )
        $Missing | Should -BeNullOrEmpty
    }
}
