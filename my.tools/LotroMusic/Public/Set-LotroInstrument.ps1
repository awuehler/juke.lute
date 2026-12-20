<#
.SYNOPSIS
    Equip an instrument, or put one away, by pressing the quickslot key
    the player bound to it.

.DESCRIPTION
    The game has no command to equip or unequip an item, so this uses the
    quickslot keys set up in %APPDATA%\LotroMusic\config.json ("quickslots";
    see Get-LotroQuickslot). Pressing an instrument's slot equips it;
    -Unequip presses the slot of kind "other" (e.g. a bow), which takes the
    instrument's place in the ranged slot.

    Music mode is left first (/music off), because in music mode the
    number keys play notes instead of using quickslots.

    -Verify ChatLog (default) then sends /music and watches for "You can't
    play music without an equipped instrument.", and sends /music off
    again. That shows whether some instrument is equipped, not which one;
    -Verify Manual asks you to look.

    Item swaps have a cooldown in game (longest on weapons such as a bow,
    to prevent exploits). When the check fails and the chat log says
    'Cooldown timer not expired', the key is pressed again after
    quickslotCooldown.retrySeconds (default 10), up to maxTries (3) in
    all. A quickslot with cooldownSeconds is never pressed again sooner
    than that after its last press.

    Needs keystroke sending on ($env:LOTROMUSIC_KEYSTROKES = '1').

.PARAMETER Name
    The quickslot's label (Lute) or key (Ctrl+7).

.PARAMETER Unequip
    Press the "other" slot to replace the instrument.

.PARAMETER Verify
    ChatLog (default), Manual (ask at the console), or None.

.PARAMETER NoAssert
    Report the result instead of throwing when the check disagrees.

.EXAMPLE
    Set-LotroInstrument Lute

.EXAMPLE
    Set-LotroInstrument -Unequip

.EXAMPLE
    Set-LotroInstrument Ctrl+8 -Verify Manual
#>
function Set-LotroInstrument {
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Equip')]
    param (
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Equip')][string]$Name,
        [Parameter(Mandatory, ParameterSetName = 'Unequip')][switch]$Unequip,
        [ValidateSet('None', 'ChatLog', 'Manual')][string]$Verify = 'ChatLog',
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [int]$WatchSeconds = 6,
        [int]$SettleMs = 1500,
        [switch]$NoAssert,
        [int]$ProcessId
    )

    $slot = if ($Unequip) { Resolve-LotroQuickslot -Unequip } else { Resolve-LotroQuickslot -Name $Name }
    $wantInstrument = $slot.Kind -eq 'instrument'
    if (-not $PSCmdlet.ShouldProcess('LOTRO', "Press $($slot.Key) ($($slot.Label))")) { return }

    $window = if ($ProcessId) { Find-LotroWindow -ProcessId $ProcessId } else { Find-LotroWindow }
    $modeArgs = @{}
    if ($TextMode) { $modeArgs.TextMode = $TextMode }
    if ($ProcessId) { $modeArgs.ProcessId = $ProcessId }

    $cool = (Get-LotroConfig).quickslotCooldown
    $retrySeconds = if ($cool -and $cool.retrySeconds) { [double]$cool.retrySeconds } else { 10 }
    $maxTries = if ($cool -and $cool.maxTries) { [int]$cool.maxTries } else { 3 }
    $cooldownPattern = (Get-EmoteCatalog).replies.cooldown

    $attempt = 0
    $cooldownSeen = $false
    while ($true) {
        $attempt++
        Wait-QuickslotCooldown -Slot $slot

        # In music mode the number keys play notes; leave it first.
        [void](Set-LotroMusicMode Off -Verify None @modeArgs)

        $mark = Get-ChatLogMark
        $sent = Invoke-LotroHotkey -Key $slot.Key -Window $window
        $script:QuickslotPressedAt[$slot.Key] = $sent.SentAt
        Start-Sleep -Milliseconds $SettleMs

        $equipped = $null
        if ($Verify -eq 'ChatLog') {
            try {
                [void](Set-LotroMusicMode On -Verify ChatLog -NoReset -WatchSeconds $WatchSeconds @modeArgs)
                $equipped = $true
            }
            catch {
                if ("$_" -notmatch 'No instrument equipped') { throw }
                $equipped = $false
            }
            if ($equipped) { [void](Set-LotroMusicMode Off -Verify None @modeArgs) }
        }

        $confirmed = $null
        if ($Verify -eq 'Manual') {
            $question = if ($wantInstrument) { "Does the character panel (C) show the $($slot.Label) in the ranged slot? (y/n)" } else { "Does the character panel (C) show the $($slot.Label) in the ranged slot, with no instrument? (y/n)" }
            $confirmed = (Read-Host $question) -match '^\s*y'
        }

        # Read after the check: the chat log runs a few seconds behind.
        $lines = @(Remove-ChatEcho -Lines @(Read-ChatLogSince -Mark $mark | ForEach-Object Line))
        $cooldown = [bool]($cooldownPattern -and @($lines | Where-Object { ($_ -replace '^\[[^\]]*\]\s*', '') -match $cooldownPattern }).Count)
        if ($cooldown) { $cooldownSeen = $true }

        $ok = if ($Verify -eq 'ChatLog') { $equipped -eq $wantInstrument } elseif ($Verify -eq 'Manual') { $confirmed } else { $null }
        # The game refuses an item swap too soon after the last one (an
        # anti-exploit cooldown, longest on weapons such as a bow): wait, try again.
        if ($cooldown -and $ok -ne $true -and $attempt -lt $maxTries) {
            Write-Host "  $($slot.Label) ($($slot.Key)): the game says 'Cooldown timer not expired'; trying again in $retrySeconds s ($($attempt + 1) of $maxTries)."
            Start-Sleep -Seconds $retrySeconds
            continue
        }
        break
    }

    if ($ok -eq $false -and -not $NoAssert) {
        $why = if ($Verify -eq 'Manual') { 'you answered no' }
        elseif ($wantInstrument) { 'the game says no instrument is equipped' }
        else { 'an instrument is still equipped (/music worked)' }
        $hint = if ($cooldown) { " The game kept answering 'Cooldown timer not expired' after $attempt tries; raise quickslotCooldown.retrySeconds or set cooldownSeconds on this quickslot." }
        else { ' Check that the quickslot still holds it and the chat box was closed.' }
        $seen = if ($lines.Count) { " Chat log after the key: $($lines -join ' | ')" } else { '' }
        throw "Pressed $($slot.Key) ($($slot.Label)) but $why.$hint$seen"
    }
    [pscustomobject]@{
        PSTypeName         = 'LotroMusic.InstrumentResult'
        Label              = $slot.Label
        Key                = $slot.Key
        Kind               = $slot.Kind
        SentAt             = $sent.SentAt
        Verify             = $Verify
        InstrumentEquipped = $equipped
        Confirmed          = $confirmed
        Ok                 = $ok
        Attempts           = $attempt
        CooldownSeen       = $cooldownSeen
        ChatLines          = $lines
    }
}
