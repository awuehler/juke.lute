#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Offline checks (no game client needed): module shape, data files,
    fixtures. Run with: Invoke-Pester .\my.tools\LotroMusic\Tests -Tag Offline
#>

BeforeDiscovery {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:publicNames = Get-ChildItem (Join-Path $root 'Public') -Filter '*.ps1' |
        ForEach-Object { @{ Name = $_.BaseName } }
    $script:fixtures = Get-ChildItem (Join-Path $PSScriptRoot 'Fixtures\_e2e') -Filter '*.abc' |
        ForEach-Object { @{ Path = $_.FullName; Name = $_.Name } }
}

BeforeAll {
    $root = Split-Path $PSScriptRoot -Parent
    $manifest = Join-Path $root 'LotroMusic.psd1'
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Module shape' -Tag Offline {
    It 'has a valid manifest' {
        { Test-ModuleManifest -Path $manifest -ErrorAction Stop } | Should -Not -Throw
    }

    It 'exports exactly the Public functions' {
        $exported = (Get-Module LotroMusic).ExportedFunctions.Keys | Sort-Object
        $files = Get-ChildItem (Join-Path $root 'Public') -Filter '*.ps1' | ForEach-Object BaseName | Sort-Object
        $exported | Should -Be $files
    }

    It 'lists every Public function in FunctionsToExport' {
        $listed = (Import-PowerShellDataFile $manifest).FunctionsToExport | Sort-Object
        $files = Get-ChildItem (Join-Path $root 'Public') -Filter '*.ps1' | ForEach-Object BaseName | Sort-Object
        $listed | Should -Be $files
    }

    It '<Name> has comment-based help' -ForEach $publicNames {
        (Get-Help $Name).Synopsis | Should -Not -BeNullOrEmpty
    }
}

Describe 'Data files' -Tag Offline {
    It 'config.json parses' {
        { Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json } | Should -Not -Throw
    }

    It 'instruments.json parses and names/aliases are unique' {
        $data = Get-Content (Join-Path $root 'instruments.json') -Raw | ConvertFrom-Json
        $all = @($data.items.name) + @($data.items.aliases | ForEach-Object { $_ })
        ($all | Group-Object | Where-Object Count -gt 1) | Should -BeNullOrEmpty
    }

    It 'every folderTag points at a known item' {
        $data = Get-Content (Join-Path $root 'instruments.json') -Raw | ConvertFrom-Json
        foreach ($tag in $data.folderTags.PSObject.Properties) {
            $data.items.name | Should -Contain $tag.Value
        }
    }
}

Describe 'E2E fixtures' -Tag Offline {
    It '<Name> has X:, T: with (m:ss), K:, and %%part-name' -ForEach $fixtures {
        $text = Get-Content -LiteralPath $Path -Raw
        $text | Should -Match '(?m)^X:\s*\d+'
        $text | Should -Match '(?m)^T:.*\(\d+:\d{2}\)'
        $text | Should -Match '(?m)^K:'
        $text | Should -Match '(?m)^%%part-name\s+\S'
    }
}
