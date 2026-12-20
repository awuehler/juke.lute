<#
.SYNOPSIS
    Load config.json from the module folder, then merge the user's own
    overrides from %APPDATA%\LotroMusic\config.json (kept out of the repo).

.NOTES
    Override file location can be changed with $env:LOTROMUSIC_CONFIG.
#>
function Get-LotroConfig {
    [CmdletBinding()]
    param ()

    $base = Get-Content -LiteralPath (Join-Path $script:ModuleRoot 'config.json') -Raw | ConvertFrom-Json

    $userPath = if ($env:LOTROMUSIC_CONFIG) { $env:LOTROMUSIC_CONFIG } else { Join-Path $env:APPDATA 'LotroMusic\config.json' }
    if (Test-Path -LiteralPath $userPath) {
        $user = Get-Content -LiteralPath $userPath -Raw | ConvertFrom-Json
        Merge-LotroObject -Target $base -Source $user
    }
    $base
}

<#
.SYNOPSIS
    Copy properties from Source onto Target, recursing into nested objects.
#>
function Merge-LotroObject {
    param (
        [Parameter(Mandatory)][psobject]$Target,
        [Parameter(Mandatory)][psobject]$Source
    )

    foreach ($prop in $Source.PSObject.Properties) {
        $existing = $Target.PSObject.Properties[$prop.Name]
        if ($existing -and $existing.Value -is [psobject] -and $prop.Value -is [psobject] -and
            $existing.Value -isnot [string] -and $prop.Value -isnot [string] -and
            $existing.Value -isnot [array] -and $prop.Value -isnot [array] -and
            $existing.Value -isnot [ValueType] -and $prop.Value -isnot [ValueType]) {
            Merge-LotroObject -Target $existing.Value -Source $prop.Value
        }
        elseif ($existing) {
            $existing.Value = $prop.Value
        }
        else {
            $Target | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value
        }
    }
}
