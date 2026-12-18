# Dev-only Pester unit tests: checks MP.AIGOV.1003-1042 skip, never pass, when their first Microsoft Graph read fails
# (issue #60). Each check's own file covers its other outcomes. Not part of the installable pack.

BeforeAll {
    foreach ($Helper in Get-ChildItem -Path "$PSScriptRoot/../pack/helpers" -Filter '*.ps1') {
        . $Helper.FullName
    }
    foreach ($Id in '1003', '1005', '1007', '1008', '1010', '1011', '1012', '1015', '1016', '1017', '1019', '1020', '1021', '1022',
        '1023', '1024', '1025', '1026', '1027', '1032', '1033', '1035', '1036', '1038', '1039', '1040', '1041', '1042') {
        . "$PSScriptRoot/../pack/tests/Test.MP.AIGOV.$Id.ps1"
    }
}

Describe 'First Graph read fails' {
    BeforeEach { Mock Add-MtTestResultDetail {} }

    It '<Function> skips NotAuthorized on a 403' -ForEach @(
        foreach ($Function in 'Test-MPAIGOV1003', 'Test-MPAIGOV1005', 'Test-MPAIGOV1008', 'Test-MPAIGOV1011', 'Test-MPAIGOV1038',
            'Test-MPAIGOV1039', 'Test-MPAIGOV1040', 'Test-MPAIGOV1041') {
            @{ Function = $Function }
        }
    ) {
        Mock Invoke-MtGraphRequest { throw '403 Forbidden' }
        & $Function | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It '<Function> skips with Error and passes the error on for any other failure' -ForEach @(
        foreach ($Function in 'Test-MPAIGOV1003', 'Test-MPAIGOV1005', 'Test-MPAIGOV1007', 'Test-MPAIGOV1008', 'Test-MPAIGOV1010',
            'Test-MPAIGOV1011', 'Test-MPAIGOV1012', 'Test-MPAIGOV1015', 'Test-MPAIGOV1016', 'Test-MPAIGOV1017', 'Test-MPAIGOV1019',
            'Test-MPAIGOV1020', 'Test-MPAIGOV1021', 'Test-MPAIGOV1022', 'Test-MPAIGOV1023', 'Test-MPAIGOV1024', 'Test-MPAIGOV1025',
            'Test-MPAIGOV1026', 'Test-MPAIGOV1027', 'Test-MPAIGOV1032', 'Test-MPAIGOV1033', 'Test-MPAIGOV1035', 'Test-MPAIGOV1036',
            'Test-MPAIGOV1038', 'Test-MPAIGOV1039', 'Test-MPAIGOV1040', 'Test-MPAIGOV1041', 'Test-MPAIGOV1042') {
            @{ Function = $Function }
        }
    ) {
        Mock Invoke-MtGraphRequest { throw '503 Service unavailable' }
        & $Function | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -cmatch '503 Service unavailable'
        }
    }
}
