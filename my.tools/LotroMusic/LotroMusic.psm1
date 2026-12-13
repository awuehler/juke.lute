<#
.SYNOPSIS
    LotroMusic module loader: dot-sources Private and Public functions and
    exports the Public ones.

.NOTES
    Design: my.tools\notes_control.md
#>

$script:ModuleRoot = $PSScriptRoot

foreach ($folder in 'Private', 'Public') {
    $path = Join-Path $PSScriptRoot $folder
    if (Test-Path -LiteralPath $path) {
        foreach ($file in Get-ChildItem -LiteralPath $path -Filter '*.ps1' -File) {
            . $file.FullName
        }
    }
}

$public = Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -File |
    ForEach-Object { $_.BaseName }
Export-ModuleMember -Function $public
