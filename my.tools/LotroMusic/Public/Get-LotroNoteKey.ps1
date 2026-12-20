<#
.SYNOPSIS
    The keys that play notes in music mode, from lotro.keymap (MusicUI),
    in keymap order: Note, Key ("Ctrl+1"), Dik, Flags, Modifiers, Vk.

.DESCRIPTION
    Which modifier each keymap flag bit means is config
    noteKeys.modifierBits (e2e level 7 asks you to confirm it by ear).

.EXAMPLE
    Get-LotroNoteKey | Format-Table Note, Key
#>
function Get-LotroNoteKey {
    [CmdletBinding()]
    param ()

    $keymap = Join-Path (Get-LotroPaths).LotroHome 'lotro.keymap'
    if (-not (Test-Path -LiteralPath $keymap)) { throw "No lotro.keymap in '$(Split-Path $keymap)'. Open the game's key mapping once to create it." }
    $bitsByMod = Get-KeymapModifierBit

    $inMusic = $false
    foreach ($line in Get-Content -LiteralPath $keymap) {
        if ($line -match '^\s{0,3}(\w+)\s*$') { $inMusic = $Matches[1] -eq 'MusicUI'; continue }
        if (-not $inMusic -or $line -notmatch '^\s*MUSIC_(\w+)\s*\[\s*Old\s*\[\s*0\s+(DIK_\w+)\s*\]\s*(0x[0-9a-fA-F]+)?') { continue }
        $note = $Matches[1]
        $dik = $Matches[2]
        $bits = if ($Matches[3]) { [Convert]::ToInt32($Matches[3], 16) } else { 0 }
        $mods = @($bitsByMod.Keys | Where-Object { $bits -band $bitsByMod[$_] })
        [pscustomobject]@{
            PSTypeName = 'LotroMusic.NoteKey'
            Note       = $note
            Key        = (@($mods) + $dik.Substring(4)) -join '+'
            Dik        = $dik
            Flags      = $bits
            Modifiers  = $mods
            Vk         = ConvertTo-NoteKeyVk $dik
        }
    }
}
