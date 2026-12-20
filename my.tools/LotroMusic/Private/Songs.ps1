<#
.SYNOPSIS
    Song helpers for /play: reading a song argument, pairing an instrument
    with its quickslot, building the /play command, and the game's "end
    song" key.
#>

$script:SongStartedAt = $null
$script:SongExpectedEnd = $null

<#
.SYNOPSIS
    Header of a song given as a header object, a FileInfo, a full path,
    or a path relative to the Music folder (with or without .abc).
#>
function Get-SongHeader {
    param ([Parameter(Mandatory)][psobject]$Song)

    if ($Song.PSObject.TypeNames -contains 'LotroMusic.AbcHeader') { return $Song }
    $path = if ($Song -is [IO.FileInfo]) { $Song.FullName } elseif ($Song.Path) { $Song.Path } else { [string]$Song }
    if (-not (Test-Path -LiteralPath $path)) {
        $music = (Get-LotroPaths).MusicPath
        $try = Join-Path $music $path
        if (-not [IO.Path]::GetExtension($try)) { $try += '.abc' }
        if (Test-Path -LiteralPath $try) { $path = $try }
        elseif (Test-Path -LiteralPath "$try.abc") { $path = "$try.abc" }
        else { throw "Song not found: '$Song' (looked in $music too)." }
    }
    ConvertFrom-AbcHeader -Path $path
}

<#
.SYNOPSIS
    The quickslot that equips an item: its "item" field, or else its
    label, resolved through instruments.json. A "+1" variant counts as the
    item. $null when there is none.
#>
function Find-InstrumentQuickslot {
    param ([Parameter(Mandatory)][string]$Item)

    $want = Resolve-InstrumentName $Item
    if (-not $want) { return }
    $hits = foreach ($s in @(Get-LotroQuickslot | Where-Object Kind -eq 'instrument')) {
        $name = if ($s.Item) { $s.Item } else { $s.Label }
        $got = Resolve-InstrumentName $name
        if ($got -and $got.Name -eq $want.Name) { $s }
    }
    @($hits)[0]
}

<#
.SYNOPSIS
    The /play command for a song: /play <path in the Music folder> [part] [sync].
#>
function Get-PlayCommand {
    param (
        [Parameter(Mandatory)][psobject]$Header,
        [int]$Part,
        [switch]$Sync,
        [ValidateSet('\', '/')][string]$PathSeparator = '\'
    )

    if (-not $Header.MusicPath) { throw "'$($Header.Path)' is not inside the LOTRO Music folder ($((Get-LotroPaths).MusicPath)); the game only plays songs from there." }
    $path = $Header.MusicPath -replace '[\\/]', $PathSeparator
    if ($path -match '\s') { throw "The game's /play cannot take a path with spaces: '$path'. Rename the file or folder." }
    $command = "/play $path"
    if ($Part) { $command += " $Part" }
    if ($Sync) { $command += ' sync' }
    $command
}

# DirectInput key codes are keyboard scan codes.
$script:ScanByDik = @{
    'DIK_GRAVE' = 0x29; 'DIK_MINUS' = 0x0C; 'DIK_EQUALS' = 0x0D; 'DIK_BACKSLASH' = 0x2B
    'DIK_LBRACKET' = 0x1A; 'DIK_RBRACKET' = 0x1B; 'DIK_SEMICOLON' = 0x27; 'DIK_APOSTROPHE' = 0x28
    'DIK_COMMA' = 0x33; 'DIK_PERIOD' = 0x34; 'DIK_SLASH' = 0x35; 'DIK_END' = 0xCF; 'DIK_PAUSE' = 0xC5
}

<#
.SYNOPSIS
    The key bound to MusicEndSong in lotro.keymap (default DIK_GRAVE, the
    ` key), as a chord the hotkey sender can press.
#>
function Get-MusicEndSongKey {
    $keymap = Join-Path (Get-LotroPaths).LotroHome 'lotro.keymap'
    $dik = 'DIK_GRAVE'
    if (Test-Path -LiteralPath $keymap) {
        $line = Select-String -LiteralPath $keymap -Pattern '^\s*MusicEndSong\b' | Select-Object -First 1
        if ($line) {
            if ($line.Line -match '\]\s*0x0*[1-9a-fA-F]') { throw "MusicEndSong is bound with a modifier in lotro.keymap ($($line.Line.Trim())); bind it to a plain key." }
            if ($line.Line -match '(DIK_\w+)') { $dik = $Matches[1] }
        }
    }
    $name = $dik.Substring(4)
    $scan = if ($script:ScanByDik.ContainsKey($dik)) { $script:ScanByDik[$dik] }
    elseif ($script:ScanByKeyName.ContainsKey($name)) { $script:ScanByKeyName[$name] }
    else { throw "MusicEndSong is bound to $dik, which this module cannot press." }
    [pscustomobject]@{ Name = $dik; Modifiers = [uint16[]]@(); Scan = [uint16]$scan }
}

<#
.SYNOPSIS
    Pick the part to play and the quickslot for its instrument.
#>
function Select-SongPart {
    param (
        [Parameter(Mandatory)][psobject]$Header,
        [int]$Part,
        [string]$Instrument
    )

    $parts = @($Header.Parts)
    if (-not $parts.Count) { throw "'$($Header.Path)' has no X: part." }
    $choices = foreach ($p in $parts) {
        $item = if ($p.Instrument) { Resolve-InstrumentName $p.Instrument } else { $null }
        $itemName = if ($item) { $item.Name } elseif ($p.Instrument) { $p.Instrument } else { $null }
        [pscustomobject]@{
            Part = $p
            Item = $itemName
            Slot = if ($item) { Find-InstrumentQuickslot -Item $item.Name } else { $null }
        }
    }

    if ($Part) {
        $c = @($choices | Where-Object { $_.Part.Number -eq $Part })[0]
        if (-not $c) { throw "'$($Header.MusicPath)' has no part $Part (parts: $(($parts | ForEach-Object Number) -join ', '))." }
        return $c
    }
    if ($Instrument) {
        $want = Resolve-InstrumentName $Instrument
        if (-not $want) {
            $slot = Resolve-LotroQuickslot -Name $Instrument
            $want = Resolve-InstrumentName $(if ($slot.Item) { $slot.Item } else { $slot.Label })
        }
        if (-not $want) { throw "Unknown instrument '$Instrument'." }
        $c = @($choices | Where-Object { $_.Item -eq $want.Name })[0]
        if (-not $c) { throw "'$($Header.MusicPath)' has no part tuned for $($want.Name) (parts: $(($choices | ForEach-Object { "$($_.Part.Number) $($_.Item)" }) -join ', '))." }
        return $c
    }
    $c = @($choices | Where-Object Slot)[0]
    if ($c) { return $c }
    if ($choices[0].Item) { return $choices[0] }
    throw "'$($Header.MusicPath)' does not say which instrument it was tuned for (no %%part-name)."
}

<#
.SYNOPSIS
    Text safe to type into chat: accents dropped, other non-ASCII and
    control characters removed, spaces collapsed, at most MaxLength.
#>
function ConvertTo-ChatText {
    param ([AllowEmptyString()][string]$Text, [int]$MaxLength = 200)

    $plain = -join ($Text.Normalize([Text.NormalizationForm]::FormD).ToCharArray() |
            Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })
    $plain = ($plain -replace '[^\x20-\x7E]', ' ' -replace '\s+', ' ').Trim()
    if ($plain.Length -gt $MaxLength) { $plain = $plain.Substring(0, $MaxLength).TrimEnd() }
    $plain
}

<#
.SYNOPSIS
    A chat line announcing a song: Template with {file}, {title},
    {instrument}, {duration} filled in, after Channel (e.g. /emote).
#>
function Format-SongAnnouncement {
    param (
        [Parameter(Mandatory)][string]$Channel,
        [Parameter(Mandatory)][string]$Template,
        [Parameter(Mandatory)][psobject]$Header,
        [Parameter(Mandatory)][psobject]$Choice
    )

    $file = [IO.Path]::GetFileNameWithoutExtension($Header.Path)
    $duration = if ($Choice.Part.Duration) { '{0}:{1:00}' -f [int][Math]::Floor($Choice.Part.Duration.TotalMinutes), $Choice.Part.Duration.Seconds } else { '' }
    $text = $Template.Replace('{file}', $file).Replace('{title}', [string]$Choice.Part.Title).Replace('{instrument}', [string]$Choice.Item).Replace('{duration}', $duration)
    $line = "$($Channel.Trim()) $(ConvertTo-ChatText $text)"
    Assert-ChatCommandAllowed -Command $line -AllowList (Get-ChatAllowList)
    $line
}

<#
.SYNOPSIS
    A random solo song (one part) from the Music folder whose instrument
    a quickslot equips, at least MinSeconds long. Skips the duet folder, files whose names the game's
    /play cannot take, songs with no length, and songs for an ExcludeItem
    instrument. Pass one -Random to draw several songs from one seed.
#>
function Select-RandomSoloSong {
    param (
        [int]$Seed,
        [int]$MinSeconds = 0,
        [string[]]$ExcludeItem = @(),
        [Random]$Random,
        [string[]]$ExcludeFolder = @('juke.duet', '_e2e'),
        [int]$MaxTries = 300
    )

    $music = (Get-LotroPaths).MusicPath
    $files = @(Get-ChildItem -LiteralPath $music -Filter '*.abc' -File -Recurse | Where-Object {
            $rel = $_.FullName.Substring($music.Length).TrimStart('\')
            $top = ($rel -split '\\')[0]
            $_.Name -match '^[A-Za-z0-9_().,&''+\-]+$' -and $rel -notmatch '\s' -and $ExcludeFolder -notcontains $top
        })
    if (-not $files.Count) { throw "No *.abc files to pick from in '$music'." }
    $rng = if ($Random) { $Random } elseif ($PSBoundParameters.ContainsKey('Seed')) { [Random]::new($Seed) } else { [Random]::new() }
    $tried = 0
    $seen = @{}
    while ($tried -lt [Math]::Min($MaxTries, $files.Count)) {
        $i = $rng.Next($files.Count)
        if ($seen.ContainsKey($i)) { continue }
        $seen[$i] = $true
        $tried++
        $h = try { ConvertFrom-AbcHeader -Path $files[$i].FullName } catch { $null }
        if (-not $h -or @($h.Parts).Count -ne 1 -or -not $h.Parts[0].Duration -or $h.Parts[0].Duration.TotalSeconds -lt $MinSeconds -or -not $h.MusicPath) { continue }
        $choice = try { Select-SongPart -Header $h } catch { $null }
        if ($choice -and $choice.Slot -and $ExcludeItem -notcontains $choice.Item) {
            return [pscustomobject]@{ Header = $h; Choice = $choice; Tried = $tried; Pool = $files.Count }
        }
    }
    throw "Tried $tried random songs in '$music'; none was a solo song for an instrument a quickslot equips."
}