<#
.SYNOPSIS
    Send one allow-listed emote (or /emote text) to the LOTRO chat box.

.DESCRIPTION
    The simplest end-to-end path into the game: the same window focus,
    key sending, and chat log read-back that /play keystroke delivery will
    use later. Each call sends exactly one command, waits for the player to
    stop typing first, and puts the previous window back in front.

    Keystroke sending must be switched on first (it is off by default):
        $env:LOTROMUSIC_KEYSTROKES = '1'      # this PowerShell session only

.PARAMETER Emote
    A canned emote, with or without the slash: dance, /wave, bow ...
    Must be on the allow-list in config.json.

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
    None (default), ChatLog (wait for the line in the chat log), or Manual
    (ask at the console whether it showed up in game).

.PARAMETER ExpectPattern
    Text to look for in the chat log. Defaults to the nonce, the -Text, or
    the emote name.

.EXAMPLE
    $env:LOTROMUSIC_KEYSTROKES = '1'
    Send-LotroEmote wave

.EXAMPLE
    Send-LotroEmote -Text 'tunes up' -Verify ChatLog

.EXAMPLE
    Send-LotroEmote dance -WhatIf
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
        [int]$ProcessId
    )

    $cfg = Get-LotroConfig
    if (-not $TextMode) {
        $TextMode = if ($cfg.delivery.keystrokes.textMode) { $cfg.delivery.keystrokes.textMode } else { 'ScanCode' }
    }

    if ($PSCmdlet.ParameterSetName -eq 'Emote') {
        $name = $Emote.Trim().TrimStart('/')
        if ($name -notmatch '^[A-Za-z]+$') { throw "Emote names are letters only: '$Emote'" }
        $command = "/$($name.ToLowerInvariant())"
        if (-not $ExpectPattern) { $ExpectPattern = $name }
    }
    else {
        if ($Verify -eq 'ChatLog' -and -not $Nonce) { $Nonce = New-E2ENonce }
        $command = "/emote $($Text.Trim())"
        if ($Nonce) { $command += " ($Nonce)" }
        if (-not $ExpectPattern) { $ExpectPattern = if ($Nonce) { $Nonce } else { $Text.Trim() } }
    }

    Assert-ChatCommandAllowed -Command $command -AllowList $cfg.delivery.keystrokes.allowList

    if (-not $PSCmdlet.ShouldProcess('LOTRO chat', "Send '$command' ($TextMode)")) { return }

    $window = if ($ProcessId) { Find-LotroWindow -ProcessId $ProcessId } else { Find-LotroWindow }
    $mark = if ($Verify -eq 'ChatLog') { Get-ChatLogMark }

    $sent = Invoke-ChatCommand -Command $command -TextMode $TextMode -Window $window

    $verified = $null
    $latency = $null
    $evidence = $null
    switch ($Verify) {
        'ChatLog' {
            if (-not (Get-ChatLogFile) -and -not $mark.Offsets.Count) {
                Write-Warning "No chat log file found under '$((Get-LotroPaths).ChatLogPath)'. Turn on chat logging in game, or set chatLogPath in the user config."
            }
            $hit = Watch-ChatLog -Pattern $ExpectPattern -Mark $mark -TimeoutSeconds $TimeoutSeconds
            $verified = [bool]$hit
            if ($hit) { $latency = $hit.LatencyMs; $evidence = $hit.Line }
        }
        'Manual' {
            $answer = Read-Host "Did '$command' show up in game? (y/n)"
            $verified = $answer -match '^\s*y'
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
        LatencyMs  = $latency
        Evidence   = $evidence
    }
}
