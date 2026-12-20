<#
.SYNOPSIS
    Parse header fields and per-part %%part-name values from one *.abc file.

.DESCRIPTION
    Each part starts at an X: line. For each part: the number (X:), the
    title (T:, as the game prints it in "You begin playing"), the length
    from the "(m:ss)" in the title, the composer (C:), and the instrument
    it was tuned for (%%part-name).

.OUTPUTS
    Path, MusicPath (relative to the Music folder, no .abc; $null when the
    file is outside it), Title and Duration of the first part, and Parts.
#>
function ConvertFrom-AbcHeader {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Path,
        [string]$MusicRoot
    )

    $full = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    $parts = [Collections.Generic.List[object]]::new()
    $current = $null
    foreach ($line in [IO.File]::ReadLines($full)) {
        if ($line -match '^X:\s*(\d+)') {
            $current = [pscustomobject]@{ Number = [int]$Matches[1]; Title = $null; Duration = $null; Composer = $null; Instrument = $null }
            $parts.Add($current)
            continue
        }
        if (-not $current) { continue }
        if ($line -match '^T:\s*(.*?)\s*$' -and -not $current.Title) {
            $current.Title = $Matches[1]
            if ($current.Title -match '\((\d+):(\d{2})\)') { $current.Duration = New-TimeSpan -Minutes ([int]$Matches[1]) -Seconds ([int]$Matches[2]) }
        }
        elseif ($line -match '^C:\s*(.*?)\s*$' -and -not $current.Composer) { $current.Composer = $Matches[1] }
        elseif ($line -match '^%%part-name\s+(.*?)\s*$' -and -not $current.Instrument) { $current.Instrument = $Matches[1] }
    }

    if (-not $MusicRoot) { $MusicRoot = (Get-LotroPaths).MusicPath }
    $musicPath = $null
    if ($MusicRoot) {
        $root = [IO.Path]::GetFullPath($MusicRoot).TrimEnd('\') + '\'
        if ($full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
            $rel = $full.Substring($root.Length)
            $musicPath = $rel.Substring(0, $rel.Length - [IO.Path]::GetExtension($rel).Length)
        }
    }

    $first = if ($parts.Count) { $parts[0] } else { $null }
    [pscustomobject]@{
        PSTypeName = 'LotroMusic.AbcHeader'
        Path       = $full
        MusicPath  = $musicPath
        Title      = if ($first) { $first.Title } else { $null }
        Duration   = if ($first) { $first.Duration } else { $null }
        Parts      = $parts.ToArray()
    }
}
