<#
.SYNOPSIS
    Stop the song this module started, before it ends (interrupt).

.DESCRIPTION
    Key (default) presses the game's MusicEndSong key, read from
    lotro.keymap (` by default). MusicOff sends /music off instead. Then
    music mode is left (/music off) unless -KeepMusicMode.

    The game writes "You stop playing your song." when the MusicEndSong
    key stops a song (seen in game 2026-12-19), so -Verify ChatLog (the
    default) waits for that line. A song that ends by itself writes
    nothing. -Verify Manual asks you instead; None only sends.

    Only stops a song that Send-PlayCommand started and that should still
    be playing, unless -Force.

.PARAMETER Method
    Key (MusicEndSong key) or MusicOff (/music off).

.PARAMETER Verify
    ChatLog (default), Manual (ask whether the music stopped), or None.

.PARAMETER NoAssert
    Report Stopped = $false instead of throwing when -Verify ChatLog sees
    no stop line after the Key method.

.PARAMETER Force
    Stop even when this module did not start a song that is still playing.

.EXAMPLE
    Stop-LotroSong

.EXAMPLE
    Stop-LotroSong -Method MusicOff -Verify Manual
#>
function Stop-LotroSong {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [ValidateSet('Key', 'MusicOff')][string]$Method = 'Key',
        [ValidateSet('None', 'ChatLog', 'Manual')][string]$Verify = 'ChatLog',
        [switch]$KeepMusicMode,
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [int]$WatchSeconds = 8,
        [switch]$NoAssert,
        [switch]$Force
    )

    $playing = $script:SongStartedAt -and $script:SongExpectedEnd -and (Get-Date) -lt $script:SongExpectedEnd
    if (-not $playing -and -not $Force) {
        Write-Warning 'No song started by this module is playing; nothing was sent. Use -Force to send the stop anyway.'
        return
    }
    $what = if ($Method -eq 'Key') { "Press MusicEndSong ($((Get-MusicEndSongKey).Name))" } else { "Send '/music off'" }
    if (-not $PSCmdlet.ShouldProcess('LOTRO', $what)) { return }

    $modeArgs = @{}
    if ($TextMode) { $modeArgs.TextMode = $TextMode }
    $mark = Get-ChatLogMark
    $sentAt = if ($Method -eq 'Key') { (Invoke-LotroHotkey -EndSong).SentAt }
    else { (Set-LotroMusicMode Off -Verify None @modeArgs).SentAt }
    $script:SongExpectedEnd = $null

    # Check before leaving music mode, so the result is about the stop itself.
    $stopped = $null
    $stopLine = $null
    if ($Verify -eq 'ChatLog') {
        $hit = Watch-ChatLog -Pattern (Get-EmoteCatalog).replies.songStopped -Regex -Mark $mark -TimeoutSeconds $WatchSeconds
        $stopped = [bool]$hit
        if ($hit) { $stopLine = $hit.Line }
    }
    elseif ($Verify -eq 'Manual') { $stopped = (Read-Host 'Did the music stop? (y/n)') -match '^\s*y' }
    $lines = @(Remove-ChatEcho -Lines @(Read-ChatLogSince -Mark $mark | ForEach-Object Line))

    if (-not $KeepMusicMode -and $Method -eq 'Key') { [void](Set-LotroMusicMode Off -Verify None @modeArgs) }

    if ($Verify -eq 'ChatLog' -and $Method -eq 'Key' -and -not $stopped -and -not $NoAssert) {
        $seen = if ($lines.Count) { " The game wrote: $($lines -join ' | ')" } else { ' The game wrote nothing.' }
        throw "Pressed MusicEndSong but no 'You stop playing your song.' line appeared within $WatchSeconds s.$seen"
    }

    [pscustomobject]@{
        PSTypeName = 'LotroMusic.StopResult'
        Method     = $Method
        SentAt     = $sentAt
        Stopped    = $stopped
        StopLine   = $stopLine
        ChatLines  = $lines
    }
}
