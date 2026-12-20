<#
.SYNOPSIS
    The keys the game plays notes with in music mode (lotro.keymap,
    MusicUI section), and a watcher that reports which notes the player
    presses. Nothing here sends keys: the player plays.
#>

# Windows virtual-key codes for the DIK_ names a note can be bound to.
$script:VkByDik = @{
    'DIK_MINUS' = 0xBD; 'DIK_EQUALS' = 0xBB; 'DIK_GRAVE' = 0xC0; 'DIK_BACKSLASH' = 0xDC
    'DIK_LBRACKET' = 0xDB; 'DIK_RBRACKET' = 0xDD; 'DIK_SEMICOLON' = 0xBA; 'DIK_APOSTROPHE' = 0xDE
    'DIK_COMMA' = 0xBC; 'DIK_PERIOD' = 0xBE; 'DIK_SLASH' = 0xBF; 'DIK_SPACE' = 0x20
}

$script:ModifierVk = [ordered]@{ Ctrl = 0x11; Shift = 0x10; Alt = 0x12 }

function ConvertTo-NoteKeyVk {
    param ([Parameter(Mandatory)][string]$Dik)

    if ($script:VkByDik.ContainsKey($Dik)) { return $script:VkByDik[$Dik] }
    $n = $Dik.Substring(4)
    if ($n -match '^[0-9]$') { return 0x30 + [int]$n }
    if ($n -match '^[A-Z]$') { return [int][char]$n }
    if ($n -match '^F([1-9]|1[0-2])$') { return 0x6F + [int]$Matches[1] }
    if ($n -match '^NUMPAD([0-9])$') { return 0x60 + [int]$Matches[1] }
    $null
}

<#
.SYNOPSIS
    The modifier bits used after a key in lotro.keymap (config
    noteKeys.modifierBits; default Shift 0x1, Ctrl 0x2, Alt 0x4, as the game's
    Key Mapping screen shows: Shift+1-8 play C4-C5, Ctrl+1-8 B2 and the sharps).
#>
function Get-KeymapModifierBit {
    $bits = [ordered]@{ Ctrl = 2; Shift = 1; Alt = 4 }
    $cfg = Get-LotroConfig
    if ($cfg.noteKeys -and $cfg.noteKeys.modifierBits) {
        foreach ($p in $cfg.noteKeys.modifierBits.PSObject.Properties) {
            if ($bits.Contains($p.Name)) { $bits[$p.Name] = [int]$p.Value }
        }
    }
    $bits
}

<#
.SYNOPSIS
    Watch the keyboard and report each note key the player presses, until
    Count presses or TimeoutSeconds. Reads key state only; sends nothing.
    Each press: At, Key ("Ctrl+1", as held), Note (or $null when that
    chord plays no note).
#>
function Wait-NoteKeyPress {
    param (
        [Parameter(Mandatory)][psobject[]]$NoteKeys,
        [int]$Count = 5,
        [int]$TimeoutSeconds = 45,
        [int]$PollMs = 10,
        [scriptblock]$OnPress
    )

    Initialize-LotroNative
    $native = [LotroMusic.Native]
    $dikByVk = @{}
    foreach ($k in $NoteKeys) { if ($k.Vk -and -not $dikByVk.ContainsKey($k.Vk)) { $dikByVk[$k.Vk] = $k.Dik } }
    $vks = @($dikByVk.Keys)
    $down = @{}
    foreach ($vk in $vks) { $down[$vk] = $native::IsKeyDown($vk) }

    $presses = [Collections.Generic.List[object]]::new()
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($presses.Count -lt $Count -and (Get-Date) -lt $deadline) {
        foreach ($vk in $vks) {
            $isDown = $native::IsKeyDown($vk)
            if ($isDown -and -not $down[$vk]) {
                $held = @($script:ModifierVk.Keys | Where-Object { $native::IsKeyDown($script:ModifierVk[$_]) })
                $match = @($NoteKeys | Where-Object { $_.Vk -eq $vk -and (@($_.Modifiers) -join '+') -eq ($held -join '+') })[0]
                $press = [pscustomobject]@{
                    At   = Get-Date
                    Key  = (@($held) + $dikByVk[$vk].Substring(4)) -join '+'
                    Note = if ($match) { $match.Note } else { $null }
                }
                $presses.Add($press)
                if ($OnPress) { & $OnPress $press }
            }
            $down[$vk] = $isDown
        }
        Start-Sleep -Milliseconds $PollMs
    }
    $presses.ToArray()
}
