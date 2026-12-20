#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Typing pre-flight, no game needed: send a chat command into a small
    scratch window this test opens, in each text mode, and check the text
    arrives exactly (shifted characters, backslash, underscore, colon).
    Exercises the real SendInput / focus path that the mocked offline tests
    skip.

.NOTES
    Tag 'Typing' (not 'Offline'): the scratch window briefly takes focus on
    the desktop. Keep hands off the keyboard while it runs (a few seconds).
        Invoke-Pester .\my.tools\LotroMusic\Tests -Tag Typing
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest

    # Opens a one-line text box in its own STA thread and reports what was
    # typed into it and how many times Enter was pressed.
    function Start-ScratchWindow {
        $sync = [hashtable]::Synchronized(@{ Handle = [IntPtr]::Zero; Close = $false; Text = $null; Enters = 0 })
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'STA'
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript({
            param ($Sync)
            Add-Type -AssemblyName System.Windows.Forms
            $form = New-Object System.Windows.Forms.Form
            $form.Text = 'LotroMusic typing test'
            $form.TopMost = $true
            $form.Width = 520; $form.Height = 90
            $box = New-Object System.Windows.Forms.TextBox
            $box.Dock = 'Fill'
            $box.Add_KeyDown({ param ($s, $e) if ($e.KeyCode -eq 'Return') { $Sync.Enters++; $e.SuppressKeyPress = $true } })
            $form.Controls.Add($box)
            $form.Add_Shown({ $Sync.Handle = $form.Handle; [void]$box.Focus() })
            $timer = New-Object System.Windows.Forms.Timer
            $timer.Interval = 100
            $timer.Add_Tick({ if ($Sync.Close) { $timer.Stop(); $Sync.Text = $box.Text; $form.Close() } })
            $timer.Start()
            [System.Windows.Forms.Application]::Run($form)
        }).AddArgument($sync)
        $async = $ps.BeginInvoke()
        $deadline = (Get-Date).AddSeconds(10)
        while ($sync.Handle -eq [IntPtr]::Zero -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 50 }
        [pscustomobject]@{ Sync = $sync; PowerShell = $ps; Runspace = $rs; Async = $async }
    }

    function Stop-ScratchWindow($Window) {
        $Window.Sync.Close = $true
        [void]$Window.PowerShell.EndInvoke($Window.Async)
        $Window.PowerShell.Dispose()
        $Window.Runspace.Dispose()
        [pscustomobject]@{ Text = $Window.Sync.Text; Enters = $Window.Sync.Enters }
    }
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Typing into a scratch window' -Tag Typing {
    BeforeAll {
        $savedSwitch = $env:LOTROMUSIC_KEYSTROKES
        $env:LOTROMUSIC_KEYSTROKES = '1'
        $userClipboard = Get-Clipboard -Raw
    }

    AfterAll {
        $env:LOTROMUSIC_KEYSTROKES = $savedSwitch
        if ($null -ne $userClipboard) { Set-Clipboard -Value $userClipboard }
    }

    It 'text mode <Mode> delivers the exact command and two Enters' -ForEach @(
        @{ Mode = 'ScanCode' }
        @{ Mode = 'Unicode' }
        @{ Mode = 'Paste' }
    ) {
        $command = '/emote Tunes up: A_B (e2e-abc123) juke.bassoon\favs\Moore_&_Sadler-Wizard''s_Walk(+1) 2'
        $scratch = Start-ScratchWindow
        $scratch.Sync.Handle | Should -Not -Be ([IntPtr]::Zero) -Because 'the scratch window should open'
        $clipBefore = if ($Mode -eq 'Paste') { 'clipboard text before the paste test' }
        if ($clipBefore) { Set-Clipboard -Value $clipBefore }
        try {
            InModuleScope LotroMusic -Parameters @{ Command = $command; Handle = $scratch.Sync.Handle; Mode = $Mode } {
                $window = [pscustomobject]@{ Handle = $Handle; ProcessId = $PID }
                Invoke-ChatCommand -Command $Command -TextMode $Mode -Window $window | Out-Null
            }
        }
        finally {
            Start-Sleep -Milliseconds 200
            $got = Stop-ScratchWindow $scratch
        }
        $got.Text | Should -BeExactly $command
        $got.Enters | Should -Be 2 -Because 'one Enter opens chat, one sends'
        if ($clipBefore) { Get-Clipboard -Raw | Should -BeExactly $clipBefore -Because 'the clipboard should be restored' }
    }
}
