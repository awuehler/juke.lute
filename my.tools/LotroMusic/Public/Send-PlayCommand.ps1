<#
.SYNOPSIS
    Play a song on the instrument it was tuned for: equip that instrument
    by its quickslot, then send /play (Keystrokes), or put the /play line
    on the clipboard (Clipboard).

.DESCRIPTION
    Each part of an *.abc file names the instrument it was tuned for
    (%%part-name). The part to play is -Part, or the part for -Instrument,
    or else the first part whose instrument has a quickslot. A song whose
    instrument has no quickslot is refused; nothing is substituted.

    Keystrokes mode:
      1. Set-LotroInstrument presses the instrument's quickslot (unless
         -NoEquip) and checks that an instrument is equipped.
      2. /music, then /play <path in the Music folder> [part] [sync].
      3. Waits for the chat log line You begin playing "<title>."
    The chat log shows that the song started, not which instrument
    played it. Stopping a song logs "You stop playing your song."; a song
    that ends by itself logs nothing.

    -Announce posts two chat lines (config play.announce): "before" just
    before /play, and "after" once the game says the song began. Each is
    the channel (default /emote) plus a template with {file}, {title} (T:
    in the ABC header), {instrument}, {duration}.

    Clipboard mode only builds the line and copies it, for pasting into chat.

    Needs keystroke sending on ($env:LOTROMUSIC_KEYSTROKES = '1') for Keystrokes.

.PARAMETER Song
    An *.abc path (full, or relative to the Music folder), a FileInfo, or
    a ConvertFrom-AbcHeader result.

.PARAMETER Part
    The X: number of the part to play.

.PARAMETER Instrument
    Play the part tuned for this instrument (item name, or a quickslot label).

.PARAMETER NoEquip
    Do not press the instrument's quickslot (it is already equipped).

.PARAMETER PathSeparator
    '\' or '/' between folders in the /play path. Default from config
    play.pathSeparator.

.PARAMETER Announce
    Post the play.announce lines into chat before and after the start.

.PARAMETER NoAssert
    Return the result instead of throwing when no start line appears.

.EXAMPLE
    Send-PlayCommand 'juke.lute\favs\Some_Song(lute)' -Mode Keystrokes

.EXAMPLE
    Send-PlayCommand $song -Instrument 'Basic Flute' -Mode Keystrokes
#>
function Send-PlayCommand {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter(Mandatory, ValueFromPipeline, Position = 0)][psobject]$Song,
        [int]$Part,
        [string]$Instrument,
        [ValidateSet('Clipboard', 'Plugin', 'Keystrokes')][string]$Mode = 'Clipboard',
        [switch]$Sync,
        [switch]$NoEquip,
        [ValidateSet('\', '/')][string]$PathSeparator,
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [int]$TimeoutSeconds,
        [switch]$Announce,
        [switch]$NoAssert
    )

    process {
        if ($Mode -eq 'Plugin') { throw [System.NotImplementedException]::new('Send-PlayCommand -Mode Plugin: planned with the MusicBridge plugin.') }

        $cfg = Get-LotroConfig
        if (-not $PathSeparator) { $PathSeparator = if ($cfg.play -and $cfg.play.pathSeparator) { $cfg.play.pathSeparator } else { '\' } }
        if (-not $TimeoutSeconds) { $TimeoutSeconds = if ($cfg.play -and $cfg.play.startTimeoutSeconds) { [int]$cfg.play.startTimeoutSeconds } else { 12 } }

        $header = Get-SongHeader $Song
        $choice = Select-SongPart -Header $header -Part $Part -Instrument $Instrument
        $multi = @($header.Parts).Count -gt 1
        $partArg = if ($Part -or $multi) { $choice.Part.Number } else { 0 }
        $command = Get-PlayCommand -Header $header -Part $partArg -Sync:$Sync -PathSeparator $PathSeparator
        Assert-ChatCommandAllowed -Command $command -AllowList (Get-ChatAllowList)
        $announceBefore = $null
        $announceAfter = $null
        if ($Announce) {
            $a = if ($cfg.play -and $cfg.play.announce) { $cfg.play.announce } else { $null }
            $channel = if ($a -and $a.channel) { $a.channel } else { '/emote' }
            $beforeText = if ($a -and $a.before) { $a.before } else { 'is about to play {file} on the {instrument}' }
            $afterText = if ($a -and $a.after) { $a.after } else { 'strikes up {title}' }
            $announceBefore = Format-SongAnnouncement -Channel $channel -Template $beforeText -Header $header -Choice $choice
            $announceAfter = Format-SongAnnouncement -Channel $channel -Template $afterText -Header $header -Choice $choice
        }

        $result = [ordered]@{
            PSTypeName  = 'LotroMusic.PlayResult'
            Song        = $header.MusicPath
            Title       = $choice.Part.Title
            Part        = $choice.Part.Number
            Item        = $choice.Item
            Quickslot   = if ($choice.Slot) { "$($choice.Slot.Label) ($($choice.Slot.Key))" } else { $null }
            Command     = $command
            Mode        = $Mode
            SentAt      = $null
            Started     = $null
            StartLine   = $null
            Duration    = $choice.Part.Duration
            ExpectedEnd = $null
            ChatLines   = @()
            AnnouncedBefore = $null
            AnnouncedAfter  = $null
        }

        if ($Mode -eq 'Clipboard') {
            if ($PSCmdlet.ShouldProcess('clipboard', "Copy '$command'")) { Set-Clipboard -Value $command }
            return [pscustomobject]$result
        }

        if (-not $choice.Slot) {
            throw "No quickslot equips $($choice.Item), which '$($header.MusicPath)' part $($choice.Part.Number) was tuned for. Add one to quickslots in %APPDATA%\LotroMusic\config.json (with ""item"": ""$($choice.Item)"")."
        }
        if (-not $PSCmdlet.ShouldProcess('LOTRO chat', "Equip $($choice.Slot.Label) and send '$command'")) { return }

        $modeArgs = @{}
        if ($TextMode) { $modeArgs.TextMode = $TextMode }
        if (-not $NoEquip) { [void](Set-LotroInstrument $choice.Slot.Key -Verify ChatLog @modeArgs) }
        # Set-LotroInstrument leaves music mode off; /music toggles, so reset only when it did not run.
        [void](Set-LotroMusicMode On -Verify None -NoReset:(-not $NoEquip) @modeArgs)

        $typeArgs = @{}
        if ($TextMode) { $typeArgs.TextMode = $TextMode }
        elseif ($cfg.delivery.keystrokes.textMode) { $typeArgs.TextMode = $cfg.delivery.keystrokes.textMode }
        if ($announceBefore) {
            [void](Invoke-ChatCommand -Command $announceBefore @typeArgs)
            $result.AnnouncedBefore = $announceBefore
        }

        $mark = Get-ChatLogMark
        $sent = Invoke-ChatCommand -Command $command @typeArgs
        $result.SentAt = $sent.SentAt

        $pattern = 'You begin playing "' + [regex]::Escape($choice.Part.Title) + '\.?"'
        $hit = Watch-ChatLog -Pattern $pattern -Regex -Mark $mark -TimeoutSeconds $TimeoutSeconds
        $result.ChatLines = @(Remove-ChatEcho -Lines @(Read-ChatLogSince -Mark $mark | ForEach-Object Line))
        $result.Started = [bool]$hit
        if ($hit) {
            $result.StartLine = $hit.Line
            $script:SongStartedAt = $sent.SentAt
            if ($choice.Part.Duration) {
                $result.ExpectedEnd = $sent.SentAt + $choice.Part.Duration
                $script:SongExpectedEnd = $result.ExpectedEnd
            }
            else { $script:SongExpectedEnd = $sent.SentAt.AddHours(1) }
            if ($announceAfter) {
                # The song is playing: a failed announcement must not stop it.
                try {
                    [void](Invoke-ChatCommand -Command $announceAfter @typeArgs)
                    $result.AnnouncedAfter = $announceAfter
                }
                catch { Write-Warning "The song started, but the announcement was not sent: $_" }
            }
        }
        elseif (-not $NoAssert) {
            $seen = if ($result.ChatLines.Count) { " The game wrote: $($result.ChatLines -join ' | ')" } else { ' The game wrote nothing.' }
            throw "Sent '$command' but no 'You begin playing' line for ""$($choice.Part.Title)"" appeared within $TimeoutSeconds s.$seen"
        }
        [pscustomobject]$result
    }
}
