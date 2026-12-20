<#
.SYNOPSIS
    Run the end-to-end Pester suite up to a given level.

.DESCRIPTION
    Runs the offline tests, then the live levels in order against the
    running LOTRO client, stopping at the first failure. Keystroke sending
    is switched on only while the tests run.

    Before starting: log a character in somewhere quiet (the /emote text is
    visible to nearby players), make sure the chat box is closed, and turn
    on chat logging for a chat tab that shows emotes.

.PARAMETER MaxLevel
    Highest level to run (0-9). Default 3: the hands-off levels. Levels 4
    (emote list, long emotes) and 5 (music mode) ask you questions, so run
    them on purpose, e.g. -Level 4,5 or -MaxLevel 5.

.PARAMETER Level
    Run only these levels (offline tests always run first).

.PARAMETER OutputPath
    NUnit XML results file. Default: Tests\e2e-results.xml.

.PARAMETER Force
    Skip the "ready?" prompt.

.EXAMPLE
    Invoke-LotroE2E

.EXAMPLE
    Invoke-LotroE2E -Level 1
#>
function Invoke-LotroE2E {
    [CmdletBinding()]
    param (
        [ValidateRange(0, 9)][int]$MaxLevel = 3,
        [ValidateRange(0, 9)][int[]]$Level,
        [string]$OutputPath,
        [switch]$Force,
        [ValidateSet('Normal', 'Detailed', 'Diagnostic')][string]$Verbosity = 'Detailed'
    )

    Import-Module Pester -MinimumVersion 5.0 -ErrorAction Stop

    $testsPath = Join-Path $script:ModuleRoot 'Tests'
    if (-not $OutputPath) { $OutputPath = Join-Path $testsPath 'e2e-results.xml' }
    $levels = if ($PSBoundParameters.ContainsKey('Level')) { @($Level | Sort-Object -Unique) } else { @(0..$MaxLevel) }

    if (-not $Force) {
        Write-Host ''
        Write-Host 'LOTRO end-to-end tests' -ForegroundColor Cyan
        Write-Host "  Levels      : $($levels -join ', ')"
        Write-Host '  Before start: character logged in, standing somewhere quiet, chat box closed,'
        Write-Host '                chat logging on for a tab that shows emotes.'
        Write-Host '  During run  : hands off the keyboard and mouse unless a test asks you something.'
        Write-Host ''
        if ((Read-Host 'Type GO to start') -ne 'GO') { Write-Host 'Cancelled.'; return }
    }

    # Offline tests, then the typing pre-flight (a scratch window, no game), then the live levels.
    $tags = @('Offline', 'Typing') + ($levels | ForEach-Object { "Level$_" })
    $quote = { param ($s) "'" + ($s -replace "'", "''") + "'" }
    # Offline test files first, the live levels last.
    $files = @(Get-ChildItem -LiteralPath $testsPath -Filter '*.Tests.ps1' |
        Sort-Object { $_.Name -eq 'E2E.Tests.ps1' }, { $_.Name -eq 'Typing.Tests.ps1' }, Name)

    # Run Pester in a child PowerShell that shares this console (so prompts
    # still work). Running it from inside this module would nest the test
    # files in the module's own scope and hide its script variables.
    $script = @(
        '$ErrorActionPreference = ''Stop'''
        'Import-Module Pester -MinimumVersion 5.0'
        '$c = New-PesterConfiguration'
        "`$c.Run.Path = @($(($files | ForEach-Object { & $quote $_.FullName }) -join ', '))"
        '$c.Run.PassThru = $true'
        '$c.Run.SkipRemainingOnFailure = ''Run'''
        "`$c.Filter.Tag = @($(($tags | ForEach-Object { & $quote $_ }) -join ', '))"
        "`$c.Output.Verbosity = $(& $quote $Verbosity)"
        '$c.TestResult.Enabled = $true'
        "`$c.TestResult.OutputPath = $(& $quote $OutputPath)"
        '$r = Invoke-Pester -Configuration $c'
        'if ($r.Result -eq ''Passed'') { exit 0 } else { exit [Math]::Max(1, $r.FailedCount + $r.FailedBlocksCount + $r.FailedContainersCount) }'
    ) -join "`n"

    $shell = (Get-Process -Id $PID).Path
    $previous = $env:LOTROMUSIC_KEYSTROKES
    $env:LOTROMUSIC_KEYSTROKES = '1'
    try {
        & $shell -NoProfile -Command $script
        $failed = $LASTEXITCODE
    }
    finally {
        $env:LOTROMUSIC_KEYSTROKES = $previous
    }

    [pscustomobject]@{
        PSTypeName  = 'LotroMusic.E2EResult'
        Levels      = $levels
        Failed      = $failed
        Passed      = ($failed -eq 0)
        ResultsFile = $OutputPath
    }
}
