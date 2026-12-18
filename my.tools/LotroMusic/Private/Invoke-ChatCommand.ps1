<#
.SYNOPSIS
    Focus the client, open chat, type an allow-listed command, send, restore focus (with guards).

.DESCRIPTION
    Sequence: allow-list check -> pacing -> wait for the player to stop
    typing -> bring LOTRO to the front -> Enter (opens chat) -> type or
    paste the command (checking focus before every key) -> Enter -> put
    the previous window back in front.

    Keystroke sending is off unless config.delivery.keystrokes.enabled is
    true (user config) or $env:LOTROMUSIC_KEYSTROKES is '1' for the session
    (Invoke-LotroE2E sets this while tests run).

.NOTES
    If focus leaves LOTRO part way through typing, sending stops and the
    error says so; the game's chat box may still hold the partial text.
#>
function Invoke-ChatCommand {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Command,
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode = 'ScanCode',
        [psobject]$Window,
        [int]$KeyDelayMs = 25,
        [int]$ChatOpenDelayMs = 250
    )

    $cfg = (Get-LotroConfig).delivery.keystrokes
    if (-not ($cfg.enabled -or $env:LOTROMUSIC_KEYSTROKES -eq '1')) {
        throw ("Keystroke sending is off. To allow it for this PowerShell session: `$env:LOTROMUSIC_KEYSTROKES = '1'. " +
            "To allow it always: set delivery.keystrokes.enabled to true in $env:APPDATA\LotroMusic\config.json.")
    }

    Assert-ChatCommandAllowed -Command $Command -AllowList (Get-ChatAllowList)
    Initialize-LotroNative
    if (-not $Window) { $Window = Find-LotroWindow }

    Wait-SendSlot -MinSeconds $cfg.minSecondsBetweenSends
    Wait-InputQuiet -QuietSeconds $cfg.userInputQuietSeconds -IdleStopMinutes $cfg.idleStopMinutes

    $native = [LotroMusic.Native]
    $target = [IntPtr]$Window.Handle
    $previous = $native::GetForegroundWindow()
    $savedClipboard = $null
    $started = Get-Date

    try {
        $wasMinimized = $native::IsMinimized($target)
        if (-not $native::ForceForeground($target, 1500)) {
            # Windows sometimes refuses right after the player switched windows; try once more.
            Start-Sleep -Milliseconds 1000
            if (-not $native::ForceForeground($target, 1500)) {
                $fg = $native::GetForegroundWindow()
                $owner = Get-Process -Id ($native::WindowProcessId($fg)) -ErrorAction SilentlyContinue
                throw "Could not bring the LOTRO window to the front (Windows kept '$($owner.ProcessName)' in front). Nothing was typed."
            }
        }
        # A client restoring from minimized may not take keys at once; any
        # letter that lands before the chat box opens is a game keybind.
        Start-Sleep -Milliseconds $(if ($wasMinimized) { 1500 } else { 150 })
        if ($native::GetForegroundWindow() -ne $target) { throw 'Focus left the LOTRO window before chat was opened; nothing was typed.' }

        [void]$native::TapScan([LotroMusic.Native]::ScanEnter, 30)
        Start-Sleep -Milliseconds $ChatOpenDelayMs

        if ($TextMode -eq 'Paste') {
            $savedClipboard = Get-Clipboard -Raw
            Set-Clipboard -Value $Command
            Start-Sleep -Milliseconds 50
            if ($native::GetForegroundWindow() -ne $target) { throw 'Focus left the LOTRO window before pasting; the chat box may be open and empty.' }
            [void]$native::PasteChord(30)
            Start-Sleep -Milliseconds 100
        }
        else {
            $typed = $native::TypeText($target, $Command, ($TextMode -eq 'Unicode'), $KeyDelayMs)
            if ($typed -lt $Command.Length) {
                throw "Focus left the LOTRO window after $typed of $($Command.Length) characters; stopped typing. The game's chat box may hold the partial command."
            }
        }

        if ($native::GetForegroundWindow() -ne $target) { throw 'Focus left the LOTRO window before Enter; the command was typed but not sent.' }
        [void]$native::TapScan([LotroMusic.Native]::ScanEnter, 30)
        $script:LastChatSendAt = Get-Date
    }
    finally {
        if ($TextMode -eq 'Paste' -and $null -ne $savedClipboard) { Set-Clipboard -Value $savedClipboard }
        if ($previous -ne [IntPtr]::Zero -and $previous -ne $target -and $native::IsWindow($previous)) {
            [void]$native::ForceForeground($previous, 800)
        }
        Set-OwnInputMark
    }

    [pscustomobject]@{
        PSTypeName = 'LotroMusic.ChatCommand'
        Command    = $Command
        TextMode   = $TextMode
        SentAt     = $script:LastChatSendAt
        DurationMs = [int]((Get-Date) - $started).TotalMilliseconds
        ProcessId  = $Window.ProcessId
    }
}
