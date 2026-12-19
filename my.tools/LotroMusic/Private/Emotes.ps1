<#
.SYNOPSIS
    Emote catalog, reply classification, and the per-character emote cache.

.NOTES
    The game answers every emote in the chat log with one of:
        You wave to everyone.                              Available
        You are not able to use the jump emote... yet...   Locked
        Unknown Command                                    Unknown
        You are too busy to do that right now.             Busy
    The locked reply also starts with "You", so refusals are checked first.
    Long emotes write only their start; how long they play is measured by
    the player (Measure-LotroEmote) and kept in the cache.
#>

$script:EmoteNamePattern = '^[A-Za-z][A-Za-z0-9_]{0,39}$'

<#
.SYNOPSIS
    Every command verb that may be sent: the config allow-list plus each
    emote name in emotes.json. The one place both the public commands and
    Invoke-ChatCommand get it from.
#>
function Get-ChatAllowList {
    @((Get-LotroConfig).delivery.keystrokes.allowList) + @((Get-EmoteCatalog).names | ForEach-Object { "/$_" })
}

function Get-EmoteCatalog {
    if (-not $script:EmoteCatalog) {
        $script:EmoteCatalog = Get-Content (Join-Path $script:ModuleRoot 'emotes.json') -Raw | ConvertFrom-Json
    }
    $script:EmoteCatalog
}

<#
.SYNOPSIS
    Normalize an emote name ("/Dance_Elf2" -> "dance_elf2"); throw if it is not a plain name.
#>
function Resolve-EmoteName {
    param ([Parameter(Mandatory)][string]$Name)

    $n = $Name.Trim().TrimStart('/')
    if ($n -notmatch $script:EmoteNamePattern) {
        throw "Emote names are letters, digits, and underscores only: '$Name'"
    }
    $n.ToLowerInvariant()
}

<#
.SYNOPSIS
    Classify the chat log lines written after an emote was sent.

.OUTPUTS
    Status (Available, Locked, Unknown, Busy, NoReply) and the line that decided it.
#>
function Get-EmoteReply {
    param ([AllowEmptyCollection()][string[]]$Lines)

    $r = (Get-EmoteCatalog).replies
    $bodies = foreach ($l in $Lines) { [pscustomobject]@{ Line = $l; Body = ($l -replace '^\[[^\]]*\]\s*', '') } }

    foreach ($check in @(
            @{ Status = 'Locked'; Pattern = $r.locked }
            @{ Status = 'Unknown'; Pattern = $r.unknown }
            @{ Status = 'Busy'; Pattern = $r.busy })) {
        $hit = $bodies | Where-Object { $_.Body -match $check.Pattern } | Select-Object -First 1
        if ($hit) { return [pscustomobject]@{ Status = $check.Status; Evidence = $hit.Line } }
    }
    $hit = $bodies | Where-Object { $_.Body -match $r.success -and $_.Body -notmatch $r.notSuccess } | Select-Object -First 1
    if ($hit) { return [pscustomobject]@{ Status = 'Available'; Evidence = $hit.Line } }
    [pscustomobject]@{ Status = 'NoReply'; Evidence = $null }
}

<#
.SYNOPSIS
    Poll the chat log after a mark until the emote reply can be classified.
#>
function Wait-EmoteReply {
    param (
        [Parameter(Mandatory)][psobject]$Mark,
        [int]$TimeoutSeconds = 10,
        [int]$PollMs = 250
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $reply = Get-EmoteReply -Lines @(Read-ChatLogSince -Mark $Mark | ForEach-Object Line)
        if ($reply.Status -eq 'Available') {
            # An unrelated "You ..." line can land first; give a refusal in
            # the same burst a moment to arrive, since refusals win.
            Start-Sleep -Milliseconds 400
            $reply = Get-EmoteReply -Lines @(Read-ChatLogSince -Mark $Mark | ForEach-Object Line)
        }
        if ($reply.Status -ne 'NoReply') {
            $reply | Add-Member -NotePropertyName LatencyMs -NotePropertyValue ([int]((Get-Date) - $Mark.Time).TotalMilliseconds)
            return $reply
        }
        Start-Sleep -Milliseconds $PollMs
    } while ((Get-Date) -lt $deadline)
    $reply | Add-Member -NotePropertyName LatencyMs -NotePropertyValue $null
    $reply
}

function Get-EmoteCachePath {
    Join-Path (Get-LotroPaths).CachePath 'emotes.json'
}

<#
.SYNOPSIS
    Read the emote cache: per-character scan results and measured durations.
#>
function Get-EmoteCache {
    $path = Get-EmoteCachePath
    $cache = if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
    foreach ($k in 'characters', 'durations') {
        if (-not $cache.PSObject.Properties[$k]) { $cache | Add-Member -NotePropertyName $k -NotePropertyValue ([pscustomobject]@{}) }
    }
    $cache
}

function Save-EmoteCache {
    param ([Parameter(Mandatory)][psobject]$Cache)

    $path = Get-EmoteCachePath
    $dir = Split-Path $path -Parent
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $Cache | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding UTF8
}

function Set-CacheEntry {
    param ([psobject]$Parent, [string]$Key, $Value)
    $Parent | Add-Member -NotePropertyName $Key -NotePropertyValue $Value -Force
}

function Get-ModuleEmoteDurationPath {
    Join-Path $script:ModuleRoot 'emote-durations.json'
}

<#
.SYNOPSIS
    The shared play times in the module's emote-durations.json (game data,
    no character names; committed with the module).
#>
function Get-ModuleEmoteDuration {
    $path = Get-ModuleEmoteDurationPath
    if (Test-Path -LiteralPath $path) { (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).durations }
}

<#
.SYNOPSIS
    Add or replace one emote's play time in emote-durations.json, keeping
    the names sorted so the file diffs cleanly.
#>
function Save-ModuleEmoteDuration {
    param (
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][double]$Seconds,
        [bool]$Loops,
        [int]$Samples = 1
    )

    $path = Get-ModuleEmoteDurationPath
    $table = [ordered]@{}
    $existing = Get-ModuleEmoteDuration
    if ($existing) { foreach ($p in $existing.PSObject.Properties) { $table[$p.Name] = $p.Value } }
    $table[$Name] = [pscustomobject]@{ seconds = $Seconds; loops = $Loops; samples = $Samples }

    $sorted = [ordered]@{}
    foreach ($k in ($table.Keys | Sort-Object)) { $sorted[$k] = $table[$k] }
    $doc = [ordered]@{
        _comment  = 'Emote play times measured in game with Measure-LotroEmote -SaveToModule: seconds from sending until the player pressed Enter. loops false: the whole run until the animation stopped by itself. loops true: one cycle, timed by hand, so it reads long. Cycle lengths and stop times for the dances are in playRules in emotes.json, which win over a hand-timed cycle.'
        durations = $sorted
    }
    $json = ($doc | ConvertTo-Json -Depth 4) -replace "`r?`n", "`r`n"
    [IO.File]::WriteAllText($path, $json + "`r`n")
}

<#
.SYNOPSIS
    The first playRules entry in emotes.json whose match fits the name, or $null.
#>
function Get-EmotePlayRule {
    param ([Parameter(Mandatory)][string]$Name)
    $rules = (Get-EmoteCatalog).playRules
    if (-not $rules) { return }
    foreach ($r in @($rules.rules)) {
        if ($Name -like $r.match) { return $r }
    }
}

<#
.SYNOPSIS
    How an emote plays, from its play rule (emotes.json) and the newest
    measurement (this machine's cache first, then the shared
    emote-durations.json). $null when there is neither.

.OUTPUTS
    seconds          one cycle for a looping emote, else the whole play
                     time; what Send-LotroEmote -Wait waits
    loops            the animation repeats
    persistent       it repeats until the character does something else
    totalSeconds     when a looping, non-persistent emote stops by itself
    cycleMin/Max     cycle length range from the rule
    measuredSeconds  the measured time (send until Enter), and samples
    source           Rule, Measured, or Rule+Measured

    A rule's cycle wins over a measured loop: a loop timed by hand includes
    the send delay and the player's reaction, so it reads long.
#>
function Get-EmoteDuration {
    param ([Parameter(Mandatory)][string]$Name)

    $m = $null
    $d = (Get-EmoteCache).durations.PSObject.Properties[$Name]
    if ($d) { $m = $d.Value }
    else {
        $shared = Get-ModuleEmoteDuration
        if ($shared -and $shared.PSObject.Properties[$Name]) { $m = $shared.$Name }
    }
    $rule = Get-EmotePlayRule $Name
    if (-not $m -and -not $rule) { return }

    $measured = if ($m) { [double]$m.seconds } else { $null }
    $samples = if ($m -and $m.PSObject.Properties['samples']) { [int]$m.samples } else { $null }

    if ($rule) {
        $total = if ($null -ne $rule.totalSeconds) { [double]$rule.totalSeconds } else { $null }
        # A measured whole run of a capped dance is better than the rounded rule.
        if ($m -and -not $m.loops -and $null -ne $total) { $total = $measured }
        $source = if ($m) { 'Rule+Measured' } else { 'Rule' }
        [pscustomobject]@{
            seconds         = [double]$rule.cycle[1]
            loops           = $true
            persistent      = [bool]$rule.persistent
            totalSeconds    = $total
            cycleMin        = [double]$rule.cycle[0]
            cycleMax        = [double]$rule.cycle[1]
            measuredSeconds = $measured
            samples         = $samples
            source          = $source
        }
    }
    else {
        $loops = [bool]$m.loops
        $total = if ($loops) { $null } else { $measured }
        [pscustomobject]@{
            seconds         = $measured
            loops           = $loops
            persistent      = $loops
            totalSeconds    = $total
            cycleMin        = $null
            cycleMax        = $null
            measuredSeconds = $measured
            samples         = $samples
            source          = 'Measured'
        }
    }
}
