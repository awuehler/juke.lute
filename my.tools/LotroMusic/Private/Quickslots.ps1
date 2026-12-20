<#
.SYNOPSIS
    Quickslot hotkeys: the player's key bindings for instruments (and the
    ranged item that replaces them), and sending one of those keys.

.NOTES
    The bindings live in the user config (%APPDATA%\LotroMusic\config.json):
        "quickslots": [
            { "key": "Ctrl+6", "label": "Bow",  "kind": "other", "cooldownSeconds": 20 },
            { "key": "Ctrl+7", "label": "Lute", "kind": "instrument" }
        ]
    kind "instrument" equips an instrument; kind "other" is a ranged item
    that takes the instrument's place, which is how an instrument is
    unequipped (the game has no unequip key or command).
    Only keys listed there can be sent.
#>

$script:ScanByKeyName = @{
    '1' = 0x02; '2' = 0x03; '3' = 0x04; '4' = 0x05; '5' = 0x06
    '6' = 0x07; '7' = 0x08; '8' = 0x09; '9' = 0x0A; '0' = 0x0B
    '-' = 0x0C; '=' = 0x0D
    'Q' = 0x10; 'W' = 0x11; 'E' = 0x12; 'R' = 0x13; 'T' = 0x14; 'Y' = 0x15; 'U' = 0x16; 'I' = 0x17; 'O' = 0x18; 'P' = 0x19
    'A' = 0x1E; 'S' = 0x1F; 'D' = 0x20; 'F' = 0x21; 'G' = 0x22; 'H' = 0x23; 'J' = 0x24; 'K' = 0x25; 'L' = 0x26
    'Z' = 0x2C; 'X' = 0x2D; 'C' = 0x2E; 'V' = 0x2F; 'B' = 0x30; 'N' = 0x31; 'M' = 0x32
    'F1' = 0x3B; 'F2' = 0x3C; 'F3' = 0x3D; 'F4' = 0x3E; 'F5' = 0x3F; 'F6' = 0x40
    'F7' = 0x41; 'F8' = 0x42; 'F9' = 0x43; 'F10' = 0x44; 'F11' = 0x57; 'F12' = 0x58
}
$script:ScanByModifier = @{ 'CTRL' = 0x1D; 'SHIFT' = 0x2A; 'ALT' = 0x38 }
$script:QuickslotPressedAt = @{}

<#
.SYNOPSIS
    Parse "Ctrl+7", "Ctrl+-", "Shift+F2" into scan codes. Throws on
    anything else.
#>
function ConvertTo-KeyChord {
    param ([Parameter(Mandatory)][string]$Key)

    $text = $Key.Trim()
    # The last character may itself be '+' or '-' ("Ctrl+-"), so split on '+'
    # only before the final key.
    $m = [regex]::Match($text, '^((?:(?:ctrl|control|shift|alt)\s*\+\s*)*)(.+)$', 'IgnoreCase')
    if (-not $m.Success) { throw "Not a key: '$Key'" }
    $main = $m.Groups[2].Value.Trim().ToUpperInvariant()
    if (-not $script:ScanByKeyName.ContainsKey($main)) {
        throw "Unsupported key '$main' in '$Key'. Use a letter, a digit, '-', '=', or F1 to F12, with Ctrl, Shift, or Alt."
    }
    $mods = @()
    foreach ($part in ($m.Groups[1].Value -split '\+')) {
        $p = $part.Trim().ToUpperInvariant()
        if (-not $p) { continue }
        if ($p -eq 'CONTROL') { $p = 'CTRL' }
        if ($mods -notcontains $p) { $mods += $p }
    }
    $order = @('CTRL', 'SHIFT', 'ALT')
    $mods = @($order | Where-Object { $mods -contains $_ })
    $name = (@($mods | ForEach-Object { $_.Substring(0, 1) + $_.Substring(1).ToLowerInvariant() }) + $main) -join '+'

    [pscustomobject]@{
        Name      = $name
        Modifiers = [uint16[]]@($mods | ForEach-Object { $script:ScanByModifier[$_] })
        Scan      = [uint16]$script:ScanByKeyName[$main]
    }
}

<#
.SYNOPSIS
    The configured quickslots, with each key normalized ("ctrl + 7" -> "Ctrl+7").
#>
function Get-LotroQuickslot {
    $slots = (Get-LotroConfig).quickslots
    foreach ($s in @($slots)) {
        if (-not $s -or -not $s.key) { continue }
        $kind = if ($s.kind) { "$($s.kind)".ToLowerInvariant() } else { 'instrument' }
        if ($kind -notin @('instrument', 'other')) { throw "Quickslot '$($s.key)': kind must be 'instrument' or 'other', not '$($s.kind)'." }
        [pscustomobject]@{
            Key   = (ConvertTo-KeyChord $s.key).Name
            Label = if ($s.label) { "$($s.label)" } else { "$($s.key)" }
            Kind  = $kind
            Item  = $s.item
            CooldownSeconds = if ($s.cooldownSeconds) { [double]$s.cooldownSeconds } else { 0 }
        }
    }
}

<#
.SYNOPSIS
    Find one quickslot by label or key. Throws when none or several match.
#>
function Resolve-LotroQuickslot {
    param (
        [string]$Name,
        [switch]$Unequip
    )

    $slots = @(Get-LotroQuickslot)
    if (-not $slots.Count) {
        throw 'No quickslots are set up. Add "quickslots" to %APPDATA%\LotroMusic\config.json, e.g. [ { "key": "Ctrl+7", "label": "Lute", "kind": "instrument" }, { "key": "Ctrl+6", "label": "Bow", "kind": "other" } ].'
    }
    if ($Unequip) {
        $hit = @($slots | Where-Object Kind -eq 'other')
        if (-not $hit.Count) { throw 'No quickslot of kind "other" (a ranged item that replaces the instrument) is set up, so there is no way to unequip.' }
        if ($hit.Count -gt 1) { throw "Several quickslots are kind ""other"" ($(($hit | ForEach-Object { "$($_.Label) $($_.Key)" }) -join ', ')); name the one to use." }
        return $hit[0]
    }

    $keyName = $null
    try { $keyName = (ConvertTo-KeyChord $Name).Name } catch { }
    $hit = @($slots | Where-Object { $_.Key -eq $keyName })
    if (-not $hit.Count) { $hit = @($slots | Where-Object { $_.Label -eq $Name }) }
    # Labels are full item names; a unique part of one is enough ("summer").
    if (-not $hit.Count -and $Name.Trim()) {
        $part = [WildcardPattern]::Escape($Name.Trim())
        $hit = @($slots | Where-Object { $_.Label -like "*$part*" })
    }
    if (-not $hit.Count) { throw "No quickslot is labelled or bound to '$Name'. Set up: $(($slots | ForEach-Object { "$($_.Label) ($($_.Key))" }) -join ', ')." }
    if ($hit.Count -gt 1) { throw "Several quickslots are labelled '$Name' ($(($hit | ForEach-Object Key) -join ', ')); use the key instead, or give them different labels." }
    $hit[0]
}

<#
.SYNOPSIS
    Wait until a quickslot's own cooldownSeconds have passed since this
    session last pressed it (the game refuses an item swap sooner).
#>
function Wait-QuickslotCooldown {
    param ([Parameter(Mandatory)][psobject]$Slot)
    if (-not $Slot.CooldownSeconds) { return }
    $last = $script:QuickslotPressedAt[$Slot.Key]
    if (-not $last) { return }
    $left = $last.AddSeconds($Slot.CooldownSeconds) - (Get-Date)
    if ($left.TotalMilliseconds -gt 0) {
        Write-Host ("  $($Slot.Label) ($($Slot.Key)): waiting {0:N0} s for its item cooldown." -f $left.TotalSeconds)
        Start-Sleep -Milliseconds ([int]$left.TotalMilliseconds)
    }
}

<#
.SYNOPSIS
    Bring LOTRO to the front and press one configured quickslot key, with
    the same guards as chat commands (keystrokes enabled, pacing, wait
    for the player to stop typing, focus checked). Never sends Enter.

    -EndSong presses the game's MusicEndSong key from lotro.keymap instead
    (the one key besides the quickslots that may be sent).
#>
function Invoke-LotroHotkey {
    [CmdletBinding(DefaultParameterSetName = 'Quickslot')]
    param (
        [Parameter(Mandatory, ParameterSetName = 'Quickslot')][string]$Key,
        [Parameter(Mandatory, ParameterSetName = 'EndSong')][switch]$EndSong,
        [psobject]$Window,
        [int]$HoldMs = 40
    )

    $cfg = (Get-LotroConfig).delivery.keystrokes
    if (-not ($cfg.enabled -or $env:LOTROMUSIC_KEYSTROKES -eq '1')) {
        throw ("Keystroke sending is off. To allow it for this PowerShell session: `$env:LOTROMUSIC_KEYSTROKES = '1'. " +
            "To allow it always: set delivery.keystrokes.enabled to true in $env:APPDATA\LotroMusic\config.json.")
    }

    if ($EndSong) { $chord = Get-MusicEndSongKey }
    else {
        $chord = ConvertTo-KeyChord $Key
        $allowed = @(Get-LotroQuickslot | ForEach-Object Key)
        if ($allowed -notcontains $chord.Name) {
            throw "Key '$($chord.Name)' is not a configured quickslot; only these can be sent: $($allowed -join ', ')."
        }
    }

    Initialize-LotroNative
    if (-not $Window) { $Window = Find-LotroWindow }

    Wait-SendSlot -MinSeconds $cfg.minSecondsBetweenSends
    Wait-InputQuiet -QuietSeconds $cfg.userInputQuietSeconds -IdleStopMinutes $cfg.idleStopMinutes

    $native = [LotroMusic.Native]
    $target = [IntPtr]$Window.Handle
    $previous = $native::GetForegroundWindow()
    try {
        $wasMinimized = $native::IsMinimized($target)
        if (-not $native::ForceForeground($target, 1500)) {
            Start-Sleep -Milliseconds 1000
            if (-not $native::ForceForeground($target, 1500)) {
                throw 'Could not bring the LOTRO window to the front. No key was pressed.'
            }
        }
        Start-Sleep -Milliseconds $(if ($wasMinimized) { 1500 } else { 150 })
        if ($native::GetForegroundWindow() -ne $target) { throw 'Focus left the LOTRO window; no key was pressed.' }
        if (-not $native::Chord($chord.Modifiers, $chord.Scan, $HoldMs)) { throw "Windows refused the key press for $($chord.Name)." }
        $script:LastChatSendAt = Get-Date
    }
    finally {
        if ($previous -ne [IntPtr]::Zero -and $previous -ne $target -and $native::IsWindow($previous)) {
            [void]$native::ForceForeground($previous, 800)
        }
        Set-OwnInputMark
    }

    [pscustomobject]@{ Key = $chord.Name; SentAt = $script:LastChatSendAt; ProcessId = $Window.ProcessId }
}
