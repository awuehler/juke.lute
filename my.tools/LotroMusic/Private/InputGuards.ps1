<#
.SYNOPSIS
    Guards that keep chat sending attended and safe: command allow-list,
    pacing between sends, waiting for the player to stop typing, and
    refusing to send after a long stretch with no player input.

.NOTES
    GetLastInputInfo also counts input this module injects, so the time of
    our own last send is remembered and input at or before it is not
    treated as player input.
#>

$script:LastOwnInputAt = [datetime]::MinValue
$script:LastHumanInputAt = Get-Date
$script:LastChatSendAt = [datetime]::MinValue

function Get-InputIdleMs {
    Initialize-LotroNative
    [double][LotroMusic.Native]::IdleMilliseconds()
}

# True while the player holds any keyboard key down. Used for "is the player
# typing": mouse moves cannot mix with our keys (a click that moves focus is
# caught by the per-key focus check), so they must not block a send.
function Get-KeyboardActive {
    Initialize-LotroNative
    [LotroMusic.Native]::AnyKeyDown()
}

<#
.SYNOPSIS
    Names of the keys held down right now, e.g. 'LControlKey (0xA2)'.
#>
function Get-HeldKeyName {
    Initialize-LotroNative
    $names = @{ 0x08 = 'Backspace'; 0x09 = 'Tab'; 0x0D = 'Enter'; 0x10 = 'Shift'; 0x11 = 'Ctrl'; 0x12 = 'Alt'; 0x1B = 'Esc'; 0x20 = 'Space'
        0x5B = 'LeftWin'; 0x5C = 'RightWin'; 0xA0 = 'LeftShift'; 0xA1 = 'RightShift'; 0xA2 = 'LeftCtrl'; 0xA3 = 'RightCtrl'; 0xA4 = 'LeftAlt'; 0xA5 = 'RightAlt' }
    foreach ($vk in [LotroMusic.Native]::HeldKeys()) {
        $n = if ($names.ContainsKey($vk)) { $names[$vk] } elseif (($vk -ge 0x30 -and $vk -le 0x39) -or ($vk -ge 0x41 -and $vk -le 0x5A)) { [string][char]$vk } else { 'key' }
        '{0} (0x{1:X2})' -f $n, $vk
    }
}

<#
.SYNOPSIS
    Update and return the time of the last input that was not ours.
#>
function Update-HumanInput {
    $now = Get-Date
    $lastInput = $now.AddMilliseconds(-(Get-InputIdleMs))
    if ($lastInput -gt $script:LastOwnInputAt.AddMilliseconds(150) -and $lastInput -gt $script:LastHumanInputAt) {
        $script:LastHumanInputAt = $lastInput
    }
    [pscustomobject]@{ Now = $now; LastInput = $lastInput; LastHumanInput = $script:LastHumanInputAt }
}

<#
.SYNOPSIS
    Throw unless the command starts with an allow-listed slash command and
    is a single plain line.
#>
function Assert-ChatCommandAllowed {
    param (
        [Parameter(Mandatory)][AllowEmptyString()][string]$Command,
        [Parameter(Mandatory)][string[]]$AllowList,
        [int]$MaxLength = 240
    )

    if ([string]::IsNullOrWhiteSpace($Command)) { throw 'Empty chat command.' }
    if ($Command -match '[\x00-\x1F\x7F]') { throw 'Chat command must be a single line with no control characters.' }
    if ($Command.Length -gt $MaxLength) { throw "Chat command is longer than $MaxLength characters." }
    $verb = ($Command.Trim() -split '\s+', 2)[0].ToLowerInvariant()
    if (-not $verb.StartsWith('/')) { throw "Chat command must start with '/': $Command" }
    if ($AllowList.ToLowerInvariant() -notcontains $verb) {
        $shown = if ($AllowList.Count -le 20) { $AllowList -join ', ' } else { 'the config.json allowList plus the emote names in emotes.json' }
        throw "'$verb' is not on the allow-list ($shown)."
    }
}

<#
.SYNOPSIS
    Wait until at least MinSeconds have passed since the last chat send.
#>
function Wait-SendSlot {
    param ([double]$MinSeconds = 2)

    $wait = $script:LastChatSendAt.AddSeconds($MinSeconds) - (Get-Date)
    if ($wait.TotalMilliseconds -gt 0) { Start-Sleep -Milliseconds ([int][Math]::Ceiling($wait.TotalMilliseconds)) }
}

<#
.SYNOPSIS
    Wait for QuietSeconds with no keyboard key held (up to TimeoutSeconds);
    throw if the player keeps typing, or if there was no player input at all
    (keyboard or mouse) for IdleStopMinutes (nobody at the computer).

.NOTES
    Two different signals: any input (GetLastInputInfo, mouse included)
    proves someone is there; only keys held down (GetAsyncKeyState) count
    as typing, so moving the mouse while a command is sent is fine.
#>
function Wait-InputQuiet {
    param (
        [double]$QuietSeconds = 2,
        [double]$TimeoutSeconds = 10,
        [double]$IdleStopMinutes = 10,
        [int]$PollMs = 40
    )

    $s = Update-HumanInput
    if (($s.Now - $s.LastHumanInput).TotalMinutes -gt $IdleStopMinutes) {
        throw "No player input for over $IdleStopMinutes minutes; refusing to send (attended use only)."
    }
    # No input of any kind for QuietSeconds: nobody is typing.
    if (($s.Now - $s.LastHumanInput).TotalSeconds -ge $QuietSeconds) { return }

    # Recent input: watch the keyboard until it has been still for QuietSeconds.
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $quietSince = Get-Date
    while ($true) {
        $now = Get-Date
        if (Get-KeyboardActive) { $quietSince = $now }
        if (($now - $quietSince).TotalSeconds -ge $QuietSeconds) { return }
        if ($now -ge $deadline) {
            $held = @(Get-HeldKeyName)
            $which = if ($held.Count) { " Windows reports these keys held down: $($held -join ', '). If you are not pressing them, tap each once to release it." } else { '' }
            throw "The player kept typing for $TimeoutSeconds seconds; not sending so keys do not mix.$which"
        }
        Start-Sleep -Milliseconds $PollMs
    }
}

function Set-OwnInputMark {
    $script:LastOwnInputAt = Get-Date
}
