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
        throw "'$verb' is not on the allow-list ($($AllowList -join ', '))."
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
    Wait for QuietSeconds with no player input (up to TimeoutSeconds); throw
    if the player keeps typing, or if there was no player input at all for
    IdleStopMinutes (nobody at the keyboard).
#>
function Wait-InputQuiet {
    param (
        [double]$QuietSeconds = 2,
        [double]$TimeoutSeconds = 10,
        [double]$IdleStopMinutes = 10
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $s = Update-HumanInput
        if (($s.Now - $s.LastHumanInput).TotalMinutes -gt $IdleStopMinutes) {
            throw "No player input for over $IdleStopMinutes minutes; refusing to send (attended use only)."
        }
        if (($s.Now - $s.LastHumanInput).TotalSeconds -ge $QuietSeconds) { return }
        if ($s.Now -ge $deadline) {
            throw "The player kept typing for $TimeoutSeconds seconds; not sending so keys do not mix."
        }
        Start-Sleep -Milliseconds 200
    }
}

function Set-OwnInputMark {
    $script:LastOwnInputAt = Get-Date
}
