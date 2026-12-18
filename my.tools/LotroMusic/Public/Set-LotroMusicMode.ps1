<#
.SYNOPSIS
    Enter or leave music mode (instrument held, number keys play notes).

.DESCRIPTION
    Sends /music (On) or /music off (Off). An instrument must already be
    equipped in the ranged slot; /music does not equip one from the bags.

    /music toggles: sent while already in music mode it leaves it. So On
    first sends /music off (harmless when not in music mode), then /music,
    and always ends in music mode. -NoReset skips the /music off.

    The game writes nothing to the chat log when music mode starts or
    ends; it only writes "You can't play music without an equipped
    instrument." when there is none. So -Verify ChatLog can only catch
    that failure, and -Verify Manual asks you to look at the character.

    Needs keystroke sending on ($env:LOTROMUSIC_KEYSTROKES = '1').

.PARAMETER Mode
    On or Off.

.PARAMETER NoReset
    With On, send only /music (it toggles; use when you know music mode is off).

.PARAMETER Verify
    ChatLog (default): fail if the game reports no instrument.
    Manual: also ask at the console whether the character is (or is no
    longer) in music mode. None: just send.

.EXAMPLE
    Set-LotroMusicMode On

.EXAMPLE
    Set-LotroMusicMode Off -Verify Manual
#>
function Set-LotroMusicMode {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter(Mandatory, Position = 0)][ValidateSet('On', 'Off')][string]$Mode,
        [ValidateSet('None', 'ChatLog', 'Manual')][string]$Verify = 'ChatLog',
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [int]$WatchSeconds = 6,
        [switch]$NoReset,
        [int]$ProcessId
    )

    $cfg = Get-LotroConfig
    if (-not $TextMode) {
        $TextMode = if ($cfg.delivery.keystrokes.textMode) { $cfg.delivery.keystrokes.textMode } else { 'ScanCode' }
    }
    $offCommand = if ($cfg.music.off) { $cfg.music.off } else { '/music off' }
    $command = if ($Mode -eq 'Off') { $offCommand } elseif ($cfg.music.on) { $cfg.music.on } else { '/music' }

    Assert-ChatCommandAllowed -Command $command -AllowList (Get-ChatAllowList)
    Assert-ChatCommandAllowed -Command $offCommand -AllowList (Get-ChatAllowList)
    if (-not $PSCmdlet.ShouldProcess('LOTRO chat', "Send '$command' ($TextMode)")) { return }

    $window = if ($ProcessId) { Find-LotroWindow -ProcessId $ProcessId } else { Find-LotroWindow }
    # /music toggles, so make sure music mode is off before turning it on.
    if ($Mode -eq 'On' -and -not $NoReset) { [void](Invoke-ChatCommand -Command $offCommand -TextMode $TextMode -Window $window) }
    $mark = if ($Verify -ne 'None') { Get-ChatLogMark }
    $sent = Invoke-ChatCommand -Command $command -TextMode $TextMode -Window $window

    $confirmed = $null
    if ($Verify -ne 'None') {
        $noInstrument = (Get-EmoteCatalog).replies.noInstrument
        $hit = Watch-ChatLog -Pattern $noInstrument -Regex -Mark $mark -TimeoutSeconds $WatchSeconds
        if ($hit -and $Mode -eq 'On') {
            throw "No instrument equipped: the game replied '$($hit.Line)'. Equip one in the ranged slot first."
        }
    }
    if ($Verify -eq 'Manual') {
        $question = if ($Mode -eq 'On') { 'Is the character now in music mode (instrument held up)? (y/n)' } else { 'Has the character left music mode (instrument put away)? (y/n)' }
        $confirmed = (Read-Host $question) -match '^\s*y'
    }

    [pscustomobject]@{
        PSTypeName = 'LotroMusic.MusicModeResult'
        Mode       = $Mode
        Command    = $command
        TextMode   = $TextMode
        SentAt     = $sent.SentAt
        Verify     = $Verify
        Confirmed  = $confirmed
    }
}
