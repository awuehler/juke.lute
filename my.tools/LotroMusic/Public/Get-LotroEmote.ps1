<#
.SYNOPSIS
    List the in-game emotes and, with -Scan, find out which ones the
    current character can use.

.DESCRIPTION
    Without -Scan, lists the emote names from emotes.json joined with the
    last scan results and measured play times from the cache
    (%LOCALAPPDATA%\LotroMusic\emotes.json, outside the repo).

    -Scan sends each emote in turn and classifies the game's chat log
    reply: Available, Locked, Unknown, Busy (tried once more), or NoReply.
    It is attended play: every emote is visible to nearby players and
    takes a few seconds, so stand somewhere quiet and stay at the keyboard
    (sending stops if you type, and after 10 minutes with no input). The
    character name is read from one "/emote checks the emote list" line,
    so results are kept per character. Results are saved after each emote,
    so a stopped scan can be resumed with -Resume.

    Needs keystroke sending on ($env:LOTROMUSIC_KEYSTROKES = '1') and chat
    logging on for a tab that shows emotes.

.PARAMETER Name
    Emote names to list or scan (wildcards allowed). Default: all.

.PARAMETER Scan
    Probe the emotes in game.

.PARAMETER Resume
    With -Scan, skip emotes this character already has a result for.

.PARAMETER Character
    Whose results to list. Default: the character scanned most recently.

.PARAMETER Force
    With -Scan, do not ask before starting.

.PARAMETER CheckInEvery
    With -Scan, ask you to press Enter after this many emotes (default 40,
    a few minutes), so a long scan stays attended and the 10 minute idle
    stop does not end it.

.EXAMPLE
    Get-LotroEmote -Name dance* -Scan

.EXAMPLE
    Get-LotroEmote | Where-Object Status -eq Available
#>
function Get-LotroEmote {
    [CmdletBinding()]
    param (
        [Parameter(Position = 0)][string[]]$Name = '*',
        [switch]$Scan,
        [switch]$Resume,
        [string]$Character,
        [switch]$Force,
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [int]$TimeoutSeconds = 8,
        [ValidateRange(1, 200)][int]$CheckInEvery = 40
    )

    $catalog = Get-EmoteCatalog
    $names = @($catalog.names | Where-Object { $n = $_; @($Name | Where-Object { $n -like $_.TrimStart('/') }).Count })
    if (-not $names.Count) { Write-Warning "No emote in emotes.json matches '$($Name -join ', ')'."; return }
    $long = @($catalog.long)

    if ($Scan) {
        $sendArgs = @{ TimeoutSeconds = $TimeoutSeconds; Verify = 'ChatLog' }
        if ($TextMode) { $sendArgs.TextMode = $TextMode }

        if (-not $Force) {
            $minutes = [Math]::Ceiling($names.Count * 4 / 60)
            Write-Host "About to send $($names.Count) emote(s), about $minutes minute(s). Nearby players will see them." -ForegroundColor Yellow
            if ((Read-Host 'Type SCAN to start') -ne 'SCAN') { Write-Host 'Cancelled.'; return }
        }

        # Learn the character name from our own /emote line: "<Name> checks the emote list (nonce)".
        $probe = Send-LotroEmote -Text 'checks the emote list' @sendArgs
        if (-not $probe.Verified) { throw "The '/emote checks the emote list' line did not show up in the chat log; is chat logging on for a tab that shows emotes?" }
        $Character = if ($probe.Evidence -match '^(?:\[[^\]]*\]\s*)?(\S+) checks the emote list') { $Matches[1] } else { 'unknown' }
        Write-Host "Scanning for $Character"

        $cache = Get-EmoteCache
        if (-not $cache.characters.PSObject.Properties[$Character]) { Set-CacheEntry $cache.characters $Character ([pscustomobject]@{}) }
        $mine = $cache.characters.$Character

        $i = 0
        $sinceCheckIn = 0
        try {
            foreach ($n in $names) {
                $i++
                if ($Resume -and $mine.PSObject.Properties[$n]) { continue }
                # A long scan runs hands-off; checking in at the console every few
                # minutes keeps it attended and resets the idle stop (10 minutes).
                if ($sinceCheckIn -ge $CheckInEvery) {
                    Read-Host "Scanned $($i - 1) of $($names.Count). Press Enter to continue (Ctrl+C stops; -Resume picks up here)" | Out-Null
                    $sinceCheckIn = 0
                }
                Write-Progress -Activity "Scanning emotes for $Character" -Status $n -PercentComplete (100 * $i / $names.Count)
                $r = Send-LotroEmote $n @sendArgs
                if ($r.Status -eq 'Busy') {
                    Start-Sleep -Seconds 3
                    $r = Send-LotroEmote $n @sendArgs
                }
                Set-CacheEntry $mine $n ([pscustomobject]@{ status = $r.Status; reply = $r.Evidence; at = (Get-Date).ToString('s') })
                Save-EmoteCache $cache
                $sinceCheckIn++
                if ($long -contains $n) { Start-Sleep -Seconds 1 }
            }
        }
        catch {
            throw "Scan stopped at '$n' ($($i - 1) of $($names.Count) saved): $($_.Exception.Message) Run the same command with -Resume to continue."
        }
        finally {
            Write-Progress -Activity "Scanning emotes for $Character" -Completed
        }
    }

    $cache = Get-EmoteCache
    if (-not $Character) {
        $latest = $cache.characters.PSObject.Properties | Sort-Object { @($_.Value.PSObject.Properties.Value.at | Sort-Object)[-1] } | Select-Object -Last 1
        if ($latest) { $Character = $latest.Name }
    }
    $mine = if ($Character -and $cache.characters.PSObject.Properties[$Character]) { $cache.characters.$Character }

    foreach ($n in $names) {
        $s = if ($mine -and $mine.PSObject.Properties[$n]) { $mine.$n }
        $d = Get-EmoteDuration $n
        [pscustomobject]@{
            PSTypeName = 'LotroMusic.Emote'
            Name       = $n
            Status     = if ($s) { $s.status } else { 'NotScanned' }
            Long       = $long -contains $n
            Seconds    = if ($d) { $d.seconds } else { $null }
            Loops      = if ($d) { [bool]$d.loops } else { $false }
            Persistent = if ($d) { [bool]$d.persistent } else { $false }
            StopsAfter = if ($d) { $d.totalSeconds } else { $null }
            Reply      = if ($s) { $s.reply } else { $null }
            Character  = $Character
        }
    }
}
