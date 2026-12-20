<#
.SYNOPSIS
    Time how long emotes play: each one is sent in game, and you press
    Enter when its animation ends.

.DESCRIPTION
    The chat log only records when an emote starts, so play time comes
    from the player watching it. For each emote:
        Enter        the animation ended (a one-shot emote)
        L + Enter    it started over (a looping emote; the time is one cycle)
        S + Enter    skip it (it did not play, or you missed it); reported
                     with Skipped true and nothing saved

    The dances already have play rules in emotes.json (cycle length, and
    whether they loop until interrupted or stop by themselves after 200
    or 400 seconds), so timing them is only a check. For a dance that
    stops by itself, press Enter when it finally stops: that records the
    whole run. The expected play is shown before each prompt.

    Emotes that do not play (locked, unknown) are skipped automatically.
    The next emote cuts a looping one short, so a list can be timed in one
    go; the last loop keeps playing until you move.

    Times are saved in the cache (%LOCALAPPDATA%\LotroMusic\emotes.json)
    and used by Send-LotroEmote -Wait. With -SaveToModule they are also
    written to emote-durations.json in the module folder, which is shared
    game data (no character names) and is committed with the module.

    Needs keystroke sending on ($env:LOTROMUSIC_KEYSTROKES = '1').

.PARAMETER Name
    Emotes to time, wildcards allowed: dance, 'dance*'.

.PARAMETER Repeat
    Time each emote this many times and keep the average (default 1).

.PARAMETER SaveToModule
    Also write the times to the module's emote-durations.json.

.PARAMETER MaxSeconds
    Stop waiting for an answer after this many seconds (0, the default,
    waits as long as it takes). A capped dance runs 200 or 400 seconds,
    so tests use 60: an emote still playing then is reported Capped, and
    nothing is saved for it (its play rule already covers it).

.EXAMPLE
    Measure-LotroEmote dance

.EXAMPLE
    Measure-LotroEmote 'dance*' -Repeat 2 -SaveToModule

.EXAMPLE
    Measure-LotroEmote dance_elf -MaxSeconds 60
#>
function Measure-LotroEmote {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, Position = 0)][string[]]$Name,
        [ValidateRange(1, 5)][int]$Repeat = 1,
        [switch]$SaveToModule,
        [ValidateRange(0, 3600)][int]$MaxSeconds = 0,
        [ValidateSet('ScanCode', 'Unicode', 'Paste')][string]$TextMode,
        [int]$TimeoutSeconds = 10
    )

    $catalog = @((Get-EmoteCatalog).names)
    $names = foreach ($pattern in $Name) {
        if ($pattern -match '[*?\[]') { $catalog | Where-Object { $_ -like $pattern.TrimStart('/') } }
        else { Resolve-EmoteName $pattern }
    }
    $names = @($names | Select-Object -Unique)
    if (-not $names.Count) { Write-Warning "No emote matches '$($Name -join ', ')'."; return }

    # Skip what a scan already found unusable for the last scanned character.
    $known = @{}
    foreach ($e in Get-LotroEmote -Name $names) { $known[$e.Name] = $e.Status }

    $sendArgs = @{ Verify = 'ChatLog'; TimeoutSeconds = $TimeoutSeconds }
    if ($TextMode) { $sendArgs.TextMode = $TextMode }

    Write-Host "Timing $($names.Count) emote(s). Watch your character; after each one:" -ForegroundColor Yellow
    Write-Host '  Enter = it ended    L + Enter = it started over (loop)    S + Enter = skip' -ForegroundColor Yellow

    foreach ($n in $names) {
        if ($known[$n] -in @('Locked', 'Unknown')) { Write-Host "  /$n skipped ($($known[$n]) in the last scan)"; continue }

        $rule = Get-EmotePlayRule $n
        if ($rule) {
            $expect = if ($rule.persistent) { 'loops until interrupted (L + Enter after one cycle)' }
            else { "loops, then stops by itself after about $($rule.totalSeconds) s (Enter when it stops)" }
            Write-Host "  /$n expected: cycle $($rule.cycle[0])-$($rule.cycle[1]) s, $expect"
        }

        $samples = @()
        $loops = $false
        $capped = $false
        $skipped = $false
        for ($i = 1; $i -le $Repeat; $i++) {
            $r = Send-LotroEmote $n @sendArgs
            if (-not $r.Verified) {
                Write-Host "  /$n did not play ($($r.Status)): $($r.Evidence)"
                break
            }
            $label = if ($Repeat -gt 1) { "/$n ($i of $Repeat)" } else { "/$n" }
            $answer = Read-TimedAnswer "  $label playing" -Seconds $MaxSeconds
            $seconds = ((Get-Date) - $r.SentAt).TotalSeconds
            if ($null -eq $answer) { $capped = $true; $samples += [double]$MaxSeconds; continue }
            if ($answer -match '^\s*s') { $samples = @(); $skipped = $true; break }
            if ($answer -match '^\s*l') { $loops = $true }
            $samples += $seconds
        }
        if ($skipped) {
            # Report the skip, so a caller can tell it from an emote that did not play.
            [pscustomobject]@{ PSTypeName = 'LotroMusic.EmoteDuration'; Name = $n; Seconds = $null; Loops = $false; Samples = 0; Capped = $false; Skipped = $true; Evidence = $r.Evidence }
            continue
        }
        if (-not $samples.Count) { continue }

        $avg = [Math]::Round(($samples | Measure-Object -Average).Average, 1)
        $entry = [pscustomobject]@{ seconds = $avg; loops = $loops; samples = $samples.Count; at = (Get-Date).ToString('s') }

        # A capped run is not a play time; the play rule already covers it.
        if (-not $capped) {
            $cache = Get-EmoteCache
            Set-CacheEntry $cache.durations $n $entry
            Save-EmoteCache $cache
        }
        if ($SaveToModule -and -not $capped) { Save-ModuleEmoteDuration -Name $n -Seconds $avg -Loops $loops -Samples $samples.Count }

        [pscustomobject]@{
            PSTypeName = 'LotroMusic.EmoteDuration'
            Name       = $n
            Seconds    = $avg
            Loops      = $loops
            Samples    = $samples.Count
            Capped     = $capped
            Skipped    = $false
            Evidence   = $r.Evidence
        }
    }
}
