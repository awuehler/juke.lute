<#
.SYNOPSIS
    Locate the lotroclient main window handle (optionally by character or process id).

.NOTES
    If more than one client runs, pass -ProcessId, or -Character when the
    character name shows up in the window title.
#>
function Find-LotroWindow {
    [CmdletBinding()]
    param (
        [string]$Character,
        [int]$ProcessId
    )

    Initialize-LotroNative

    $procs = @(Get-Process -Name 'lotroclient64', 'lotroclient' -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
    if ($ProcessId) { $procs = @($procs | Where-Object Id -eq $ProcessId) }
    if ($Character) {
        $named = @($procs | Where-Object { $_.MainWindowTitle -like "*$Character*" })
        if ($named.Count) { $procs = $named }
    }

    if ($procs.Count -eq 0) {
        throw 'No LOTRO client window found (lotroclient64.exe or lotroclient.exe). Start the game and log in a character first.'
    }
    if ($procs.Count -gt 1) {
        $list = ($procs | ForEach-Object { "$($_.Id) '$($_.MainWindowTitle)'" }) -join ', '
        throw "More than one LOTRO client is running ($list). Pass -ProcessId to choose one."
    }

    $p = $procs[0]

    # Windows blocks input from a normal process into an elevated one (UIPI).
    $elevatedTarget = $false
    try { $null = $p.Handle } catch { $elevatedTarget = $true }
    $meAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($elevatedTarget -and -not $meAdmin) {
        Write-Warning 'LOTRO appears to run as administrator; keys sent from this non-elevated session will be blocked. Run PowerShell as administrator, or start LOTRO normally.'
    }

    [pscustomobject]@{
        PSTypeName  = 'LotroMusic.Window'
        Handle      = $p.MainWindowHandle
        ProcessId   = $p.Id
        ProcessName = $p.ProcessName
        Title       = $p.MainWindowTitle
    }
}
