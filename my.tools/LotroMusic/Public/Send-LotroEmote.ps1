<#
.SYNOPSIS
    Send one emote (or /emote text) to the LOTRO chat box.

.DESCRIPTION
    The simplest end-to-end path into the game: the same window focus,
    key sending, and chat log read-back that /play keystroke delivery will
    use later. Each call sends exactly one command, waits for the player to
    stop typing first, and puts the previous window back in front.

    A canned emote may be any name in emotes.json (the in-game emote list)
    or on the config.json allow-list. With -Verify ChatLog the game's reply
    decides the Status: Available, Locked ("not able to use the x emote"),
    Unknown ("Unknown Command"), Busy ("too busy"), or NoReply.

    Keystroke sending must be switched on first (it is off by default):
        $env:LOTROMUSIC_KEYSTROKES = '1'      # this PowerShell session only

.PARAMETER Emote
    A canned emote, with or without the slash: dance, /wave, dance_elf2 ...

.PARAMETER Text
    Free text for /emote, e.g. "tunes up" sends "/emote tunes up".

.PARAMETER Nonce
    A unique marker appended to -Text as " (<nonce>)" so the chat log line
    can be matched to this send. Generated automatically when -Verify
    ChatLog is used with -Text.

.PARAMETER TextMode
    ScanCode (default; LOTRO reads DirectInput scan codes), Unicode, or
    Paste (clipboard + Ctrl+V; the clipboard text is restored afterwards).

.PARAMETER Verify
    None (default), ChatLog (read the game's reply from the chat log), or
    Manual (ask at the console whether it showed up in game).

.PARAMETER ExpectPattern
    Text to look for in the chat log instead of classifying the reply.
    Defaults to the nonce or the -Text for /emote text.

.PARAMETER Wait
    After sending, wait for the emote's play time (Get-EmoteDuration: the
    dance rules in emotes.json, or the time measured by Measure-LotroEmote),
    so the next command does not cut it short. For a looping emote that is
    one cycle, not its whole run (a capped dance runs 200 or 400 seconds).

.PARAMETER WaitSeconds
    After sending, wait this many seconds (overrides the measured time).

.EXAMPLE
    $env:LOTROMUSIC_KEYSTROKES = '1'
    Send-LotroEmote wave

.EXAMPLE
    Send-LotroEmote dance_jig -Verify ChatLog -Wait

.EXAMPLE
    Send-LotroEmote -Text 'tunes up' -Verify ChatLog
#>
function Send-LotroEmote {
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Emote')]
    param (
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Emote')][string]$Emote,
        [Parameter(Mandatory, ParameterSetName = 'Text')][string]$Text,
        [Parameter(ParameterSetName = 'Text')][ValidatePattern('^[A-Za-z0-9-]{1,24}$')][string]$Nonce,
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [ValidateSet('None', 'ChatLog', 'Manual')][string]$Verify = 'None',
        [string]$ExpectPattern,
        [int]$TimeoutSeconds = 10,
        [Parameter(ParameterSetName = 'Emote')][switch]$Wait,
        [Parameter(ParameterSetName = 'Emote')][double]$WaitSeconds,
        [int]$ProcessId
    )

    $cfg = Get-LotroConfig
    if (-not $TextMode) {
        $TextMode = if ($cfg.delivery.keystrokes.textMode) { $cfg.delivery.keystrokes.textMode } else { 'ScanCode' }
    }
    # The config allow-list plus every emote from the in-game list.
    $allow = Get-ChatAllowList

    $name = $null
    if ($PSCmdlet.ParameterSetName -eq 'Emote') {
        $name = Resolve-EmoteName $Emote
        $command = "/$name"
    }
    else {
        if ($Verify -eq 'ChatLog' -and -not $Nonce) { $Nonce = New-E2ENonce }
        $command = "/emote $($Text.Trim())"
        if ($Nonce) { $command += " ($Nonce)" }
        if (-not $ExpectPattern) { $ExpectPattern = if ($Nonce) { $Nonce } else { $Text.Trim() } }
    }

    Assert-ChatCommandAllowed -Command $command -AllowList $allow

    if (-not $PSCmdlet.ShouldProcess('LOTRO chat', "Send '$command' ($TextMode)")) { return }

    $window = if ($ProcessId) { Find-LotroWindow -ProcessId $ProcessId } else { Find-LotroWindow }
    $mark = if ($Verify -eq 'ChatLog') { Get-ChatLogMark }

    $sent = Invoke-ChatCommand -Command $command -TextMode $TextMode -Window $window

    $verified = $null
    $status = $null
    $latency = $null
    $evidence = $null
    switch ($Verify) {
        'ChatLog' {
            if (-not (Get-ChatLogFile) -and -not $mark.Offsets.Count) {
                Write-Warning "No chat log file found under '$((Get-LotroPaths).ChatLogPath)'. Turn on chat logging in game, or set chatLogPath in the user config."
            }
            if ($ExpectPattern) {
                $hit = Watch-ChatLog -Pattern $ExpectPattern -Mark $mark -TimeoutSeconds $TimeoutSeconds
                $verified = [bool]$hit
                $status = if ($hit) { 'Available' } else { 'NoReply' }
                if ($hit) { $latency = $hit.LatencyMs; $evidence = $hit.Line }
            }
            else {
                # Classify the reply: a refusal line also names the emote, so
                # matching the name alone would pass a locked emote.
                $reply = Wait-EmoteReply -Mark $mark -TimeoutSeconds $TimeoutSeconds
                $status = $reply.Status
                $verified = $status -eq 'Available'
                $latency = $reply.LatencyMs
                $evidence = $reply.Evidence
            }
        }
        'Manual' {
            $answer = Read-Host "Did '$command' show up in game? (y/n)"
            $verified = $answer -match '^\s*y'
            $status = if ($verified) { 'Available' } else { 'NoReply' }
        }
    }

    if ($name -and ($Wait -or $WaitSeconds)) {
        $seconds = $WaitSeconds
        if (-not $seconds) {
            $d = Get-EmoteDuration $name
            if ($d -and $d.seconds) { $seconds = [double]$d.seconds }
            else { Write-Warning "No measured play time for '$name' yet; run Measure-LotroEmote $name. Not waiting." }
        }
        if ($seconds -and $verified -ne $false) {
            $left = $sent.SentAt.AddSeconds($seconds) - (Get-Date)
            if ($left.TotalMilliseconds -gt 0) { Start-Sleep -Milliseconds ([int]$left.TotalMilliseconds) }
        }
    }

    [pscustomobject]@{
        PSTypeName = 'LotroMusic.EmoteResult'
        Command    = $command
        TextMode   = $TextMode
        Nonce      = $Nonce
        SentAt     = $sent.SentAt
        Verify     = $Verify
        Verified   = $verified
        Status     = $status
        LatencyMs  = $latency
        Evidence   = $evidence
    }
}
