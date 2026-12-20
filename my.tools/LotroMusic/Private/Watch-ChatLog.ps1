<#
.SYNOPSIS
    Chat log reading: mark the current end of the log file(s), read what
    was written after the mark, and wait for a line matching a pattern
    (e.g. an e2e nonce).

.NOTES
    The log file name and folder are still an open question (see
    notes_control.md). By default every file matching chatLogFilter
    ('*.txt') in the LOTRO home folder is watched, including files created
    after the mark; set chatLogPath (a file or a folder) in the user config
    once the real location is known. Logs may be ANSI/UTF-8 or UTF-16; the
    byte order mark decides.
#>

function Get-ChatLogFile {
    param ([string]$Path, [string]$Filter)

    $paths = Get-LotroPaths
    if (-not $Path) { $Path = $paths.ChatLogPath }
    if (-not $Filter) { $Filter = $paths.ChatLogFilter }
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return Get-Item -LiteralPath $Path }
    if (Test-Path -LiteralPath $Path -PathType Container) {
        return Get-ChildItem -LiteralPath $Path -File -Filter $Filter
    }
}

<#
.SYNOPSIS
    Current length of a file another process may be writing to.
#>
function Get-LiveFileLength {
    param ([Parameter(Mandatory)][string]$Path)

    $stream = [IO.File]::Open($Path, 'Open', 'Read', [IO.FileShare]'ReadWrite, Delete')
    try { $stream.Length } finally { $stream.Dispose() }
}

<#
.SYNOPSIS
    Remember the current length of every chat log file, so later reads
    only see what was written afterwards.
#>
function Get-ChatLogMark {
    param ([string]$Path, [string]$Filter)

    $offsets = @{}
    foreach ($f in Get-ChatLogFile -Path $Path -Filter $Filter) { $offsets[$f.FullName] = Get-LiveFileLength $f.FullName }
    [pscustomobject]@{
        PSTypeName = 'LotroMusic.ChatLogMark'
        Path       = $Path
        Filter     = $Filter
        Time       = Get-Date
        Offsets    = $offsets
    }
}

<#
.SYNOPSIS
    Return the complete lines written to the chat log(s) after a mark.
#>
function Read-ChatLogSince {
    param ([Parameter(Mandatory)][psobject]$Mark)

    foreach ($f in Get-ChatLogFile -Path $Mark.Path -Filter $Mark.Filter) {
        $start = 0
        if ($Mark.Offsets.ContainsKey($f.FullName)) { $start = [long]$Mark.Offsets[$f.FullName] }
        $stream = [IO.File]::Open($f.FullName, 'Open', 'Read', [IO.FileShare]'ReadWrite, Delete')
        try {
            # The directory listing's size lags while the game holds the log
            # open for writing; the open handle's length is current.
            $length = $stream.Length
            if ($length -lt $start) { $start = 0 }    # file was truncated or replaced
            if ($length -le $start) { continue }

            $bom = New-Object byte[] 3
            $n = $stream.Read($bom, 0, 3)
            $encoding = [Text.Encoding]::Default
            if ($n -ge 2 -and $bom[0] -eq 0xFF -and $bom[1] -eq 0xFE) { $encoding = [Text.Encoding]::Unicode }
            elseif ($n -ge 3 -and $bom[0] -eq 0xEF -and $bom[1] -eq 0xBB -and $bom[2] -eq 0xBF) { $encoding = [Text.Encoding]::UTF8 }
            if ($encoding -eq [Text.Encoding]::Unicode -and ($start % 2) -ne 0) { $start++ }

            [void]$stream.Seek($start, 'Begin')
            $buffer = New-Object byte[] ($length - $start)
            $read = 0
            while ($read -lt $buffer.Length) {
                $r = $stream.Read($buffer, $read, $buffer.Length - $read)
                if ($r -le 0) { break }
                $read += $r
            }
        }
        finally { $stream.Dispose() }

        $text = $encoding.GetString($buffer, 0, $read).TrimStart([char]0xFEFF)
        $lines = $text -split "`r?`n"
        # The last piece is either '' (text ended with a line break) or a line
        # still being written; skip it either way. It is read again, complete,
        # on a later call because reads always start from the mark.
        for ($i = 0; $i -lt $lines.Count - 1; $i++) {
            if ($lines[$i] -ne '') {
                [pscustomobject]@{ File = $f.FullName; Line = $lines[$i] }
            }
        }
    }
}

<#
.SYNOPSIS
    Fold the game's echoes back into one line.

.DESCRIPTION
    The game can log one event twice when two filters on the logged chat tab
    both carry it (hand-typed emotes double too). The copies have the same
    text, and their timestamps are the same or one second apart (seen:
    08:20:16 and 08:20:17). Sends are at least two seconds apart, so a real
    second send is never folded away.
#>
function Remove-ChatEcho {
    param ([AllowEmptyCollection()][string[]]$Lines, [int]$MaxGapSeconds = 1)

    $prevBody = $null
    $prevTime = $null
    foreach ($l in $Lines) {
        $time = $null
        $body = $l
        if ($l -match '^\[(?<t>[^\]]+)\]\s*(?<b>.*)$') {
            $body = $Matches.b
            $parsed = [datetime]::MinValue
            if ([datetime]::TryParseExact($Matches.t, 'MM/dd hh:mm:ss tt', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$parsed)) { $time = $parsed }
        }
        $echo = $null -ne $prevBody -and $body -ceq $prevBody -and (
            ($null -eq $time -and $null -eq $prevTime) -or
            ($null -ne $time -and $null -ne $prevTime -and [Math]::Abs(($time - $prevTime).TotalSeconds) -le $MaxGapSeconds))
        if (-not $echo) { $l }
        $prevBody = $body
        $prevTime = $time
    }
}

<#
.SYNOPSIS
    Tail the chat log file and wait for a line matching a pattern (e.g. an e2e nonce).

.OUTPUTS
    The first matching line with its latency since the mark, or $null on timeout.
#>
function Watch-ChatLog {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Pattern,
        [psobject]$Mark,
        [switch]$Regex,
        [int]$TimeoutSeconds = 10,
        [int]$PollMs = 250
    )

    if (-not $Mark) { $Mark = Get-ChatLogMark }
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        foreach ($entry in Read-ChatLogSince -Mark $Mark) {
            # A regex may be anchored to the start of the message (^You stop...): try the line, then the text after its timestamp.
            $hit = if ($Regex) { $entry.Line -match $Pattern -or ($entry.Line -replace '^\[[^\]]*\]\s*', '') -match $Pattern } else { $entry.Line.IndexOf($Pattern, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
            if ($hit) {
                $now = Get-Date
                return [pscustomobject]@{
                    PSTypeName = 'LotroMusic.ChatLogMatch'
                    Line       = $entry.Line
                    File       = $entry.File
                    FoundAt    = $now
                    LatencyMs  = [int]($now - $Mark.Time).TotalMilliseconds
                }
            }
        }
        Start-Sleep -Milliseconds $PollMs
    } while ((Get-Date) -lt $deadline)
    $null
}
