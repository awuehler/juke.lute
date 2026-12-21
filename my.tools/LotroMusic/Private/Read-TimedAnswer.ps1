<#
.SYNOPSIS
    Read-Host with a time limit: returns the typed line, or $null when
    the time runs out first.

.NOTES
    With no limit (Seconds 0), or when the console input is redirected
    (no keys to poll), this is plain Read-Host.
#>
function Read-TimedAnswer {
    param (
        [Parameter(Mandatory)][string]$Prompt,
        [double]$Seconds = 0
    )

    $canPoll = $true
    try { if ([Console]::IsInputRedirected) { $canPoll = $false } } catch { $canPoll = $false }
    if ($Seconds -le 0 -or -not $canPoll) { return Read-Host $Prompt }

    Write-Host "${Prompt}: " -NoNewline
    $deadline = (Get-Date).AddSeconds($Seconds)
    $typed = New-Object System.Text.StringBuilder
    while ((Get-Date) -lt $deadline) {
        while ([Console]::KeyAvailable) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq [ConsoleKey]::Enter) { Write-Host ''; return $typed.ToString() }
            if ($k.Key -eq [ConsoleKey]::Backspace) {
                if ($typed.Length) { [void]$typed.Remove($typed.Length - 1, 1); Write-Host "`b `b" -NoNewline }
            }
            elseif (-not [char]::IsControl($k.KeyChar)) { [void]$typed.Append($k.KeyChar); Write-Host $k.KeyChar -NoNewline }
        }
        Start-Sleep -Milliseconds 50
    }
    Write-Host " (stopped waiting after $Seconds s)"
    $null
}

<#
.SYNOPSIS
    Drop keys already typed into this console, so keys pressed while the
    console (not the game) had focus can't answer the next question.
#>
function Clear-ConsoleInput {
    try { if ([Console]::IsInputRedirected) { return } } catch { return }
    try { $Host.UI.RawUI.FlushInputBuffer() } catch { }
    try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch { }
}

<#
.SYNOPSIS
    Ask a y/n question until the answer starts with y or n; returns $true
    for y. Typed-ahead keys are dropped first.
#>
function Read-YesNo {
    param ([Parameter(Mandatory)][string]$Prompt)

    Clear-ConsoleInput
    while ($true) {
        $a = Read-Host $Prompt
        if ($a -match '^\s*y') { return $true }
        if ($a -match '^\s*n') { return $false }
        Write-Host '    Please answer y or n.'
    }
}
