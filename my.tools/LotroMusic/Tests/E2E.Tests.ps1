#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    End-to-end levels 0-7 against a live, attended LOTRO client.
    Run through Invoke-LotroE2E (which enforces level order and switches
    keystroke sending on only for the run):
        Invoke-LotroE2E              # offline tests + levels 0-3
        Invoke-LotroE2E -Level 1     # offline tests + level 1 only

.NOTES
    Levels 0-3 are built (step 1); 4-7 are marked -Skip until their build
    steps land (see my.tools\notes_control.md, "End To End Tests").

    Copy e2e-config.example.json to e2e-config.json (git-ignored) to change
    the emote text, emotes, timeouts, or verification ("ChatLog" or
    "Manual"). Findings (working text mode, latency) are saved to
    e2e-state.json (git-ignored) for later levels.
#>

BeforeDiscovery {
    # -ForEach data must exist at discovery time, before BeforeAll runs.
    $discoveryConfig = Join-Path $PSScriptRoot 'e2e-config.json'
    if (-not (Test-Path $discoveryConfig)) { $discoveryConfig = Join-Path $PSScriptRoot 'e2e-config.example.json' }
    $discoveryEmotes = @((Get-Content $discoveryConfig -Raw | ConvertFrom-Json).emotes)
}

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest

    $configPath = Join-Path $PSScriptRoot 'e2e-config.json'
    if (-not (Test-Path $configPath)) { $configPath = Join-Path $PSScriptRoot 'e2e-config.example.json' }
    $e2e = Get-Content $configPath -Raw | ConvertFrom-Json
    $verifyBy = if ($e2e.verify) { $e2e.verify } else { 'ChatLog' }
    $statePath = Join-Path $PSScriptRoot 'e2e-state.json'

    function Get-E2EState {
        if (Test-Path $statePath) { Get-Content $statePath -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
    }

    function Save-E2EState([hashtable]$Values) {
        $state = Get-E2EState
        foreach ($k in $Values.Keys) { $state | Add-Member -NotePropertyName $k -NotePropertyValue $Values[$k] -Force }
        $state | ConvertTo-Json | Set-Content $statePath
    }

    function Get-E2ETextMode {
        $s = Get-E2EState
        if ($s.textMode) { $s.textMode } else { 'ScanCode' }
    }
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Level 0 - window' -Tag Level0, E2E {
    It 'finds exactly one client window' {
        $w = InModuleScope LotroMusic { Find-LotroWindow }
        $w.Handle | Should -Not -Be ([IntPtr]::Zero)
        Write-Host "    client: $($w.ProcessName) pid $($w.ProcessId) '$($w.Title)'"
    }

    It 'brings the client to the front and puts the previous window back' {
        InModuleScope LotroMusic {
            $w = Find-LotroWindow
            $native = [LotroMusic.Native]
            $before = $native::GetForegroundWindow()
            try {
                $native::ForceForeground($w.Handle, 1500) | Should -BeTrue
                Start-Sleep -Milliseconds 300
                $native::GetForegroundWindow() | Should -Be $w.Handle
            }
            finally {
                $restored = $native::ForceForeground($before, 1500)
                Set-OwnInputMark
            }
            $restored | Should -BeTrue
            $native::GetForegroundWindow() | Should -Be $before
        }
    }
}

Describe 'Level 1 - single emote round trip' -Tag Level1, E2E {
    BeforeAll {
        $script:modeResults = @{}
    }

    It 'has a chat log to read back from (or manual verification)' {
        if ($verifyBy -eq 'Manual') { Set-ItResult -Skipped -Because 'e2e-config.json sets verify to Manual' ; return }
        $files = InModuleScope LotroMusic { @(Get-ChatLogFile) }
        $where = InModuleScope LotroMusic { (Get-LotroPaths).ChatLogPath }
        $files.Count | Should -BeGreaterThan 0 -Because "chat logging must be on in game (looked in '$where'); or set chatLogPath in $env:APPDATA\LotroMusic\config.json"
        Write-Host "    chat log: $(($files | Sort-Object LastWriteTime | Select-Object -Last 1).FullName)"
    }

    It 'text mode <Mode> gets a nonce /emote into the game' -ForEach @(
        @{ Mode = 'ScanCode' }
        @{ Mode = 'Unicode' }
        @{ Mode = 'Paste' }
    ) {
        $r = Send-LotroEmote -Text $e2e.emoteText -TextMode $Mode -Verify $verifyBy -TimeoutSeconds $e2e.timeoutSeconds
        $script:modeResults[$Mode] = $r
        if ($r.Verified) {
            Write-Host "    $Mode ok, $($r.LatencyMs) ms: $($r.Evidence)"
        }
        else {
            Set-ItResult -Inconclusive -Because "'$($r.Command)' did not show up using $Mode"
        }
    }

    It 'at least one text mode works (saved for later levels)' {
        $working = @('ScanCode', 'Unicode', 'Paste') | Where-Object { $script:modeResults[$_].Verified }
        $working | Should -Not -BeNullOrEmpty -Because ('no text mode was confirmed. If you saw the emotes in game, the keys work and the chat log is the problem ' +
            '(wrong file, or the game writes it late): set "verify": "Manual" in Tests\e2e-config.json, or set chatLogPath')
        $chosen = @($working)[0]
        Save-E2EState @{ textMode = $chosen; workingTextModes = @($working); level1At = (Get-Date).ToString('o') }
        Write-Host "    using text mode: $chosen"
    }
}

Describe 'Level 2 - repeated emotes' -Tag Level2, E2E {
    BeforeAll {
        $mode = Get-E2ETextMode
        $mark = InModuleScope LotroMusic { Get-ChatLogMark }
        $script:results = foreach ($i in 1..5) {
            Send-LotroEmote -Text "$($e2e.emoteText) $i" -TextMode $mode -Verify $verifyBy -TimeoutSeconds $e2e.timeoutSeconds
        }
        $script:lines = if ($verifyBy -eq 'ChatLog') {
            # The game can show one event twice (same timestamp, same text) when two chat
            # filters on the logged tab both carry emotes; it does this for hand-typed
            # emotes too. Fold those back into one line. A real double send lands at a
            # different timestamp, because sends are at least minSecondsBetweenSends apart.
            $raw = InModuleScope LotroMusic -Parameters @{ Mark = $mark } { @(Read-ChatLogSince -Mark $Mark).Line }
            $prev = $null
            @(foreach ($l in $raw) { if ($l -cne $prev) { $l }; $prev = $l })
        }
    }

    It 'all five emotes show up' {
        @($script:results | Where-Object Verified).Count | Should -Be 5
    }

    It 'each nonce appears exactly once, in send order' {
        if ($verifyBy -ne 'ChatLog') { Set-ItResult -Skipped -Because 'needs chat log verification'; return }
        $positions = foreach ($r in $script:results) {
            $hits = @(for ($i = 0; $i -lt $script:lines.Count; $i++) { if ($script:lines[$i] -like "*$($r.Nonce)*") { $i } })
            $hits.Count | Should -Be 1 -Because "nonce $($r.Nonce) should appear once (identical back-to-back echoes are already folded)"
            $hits[0]
        }
        $positions | Should -Be ($positions | Sort-Object)
    }

    It 'reports latency' {
        if ($verifyBy -ne 'ChatLog') { Set-ItResult -Skipped -Because 'needs chat log verification'; return }
        $lat = @($script:results.LatencyMs | Sort-Object)
        $median = $lat[[int][Math]::Floor($lat.Count / 2)]
        Write-Host "    latency ms: median $median, worst $($lat[-1]) ($($lat -join ', '))"
        Save-E2EState @{ latencyMedianMs = $median; latencyWorstMs = $lat[-1] }
        $lat[-1] | Should -BeLessThan ($e2e.timeoutSeconds * 1000)
    }

    It 'canned emote <_> is accepted' -ForEach $discoveryEmotes {
        $r = Send-LotroEmote $_ -TextMode (Get-E2ETextMode) -Verify $verifyBy -TimeoutSeconds $e2e.timeoutSeconds
        if (-not $r.Verified) { Set-ItResult -Inconclusive -Because "no chat log line containing '$($_.TrimStart('/'))' (the game's wording may differ)" }
    }
}

Describe 'Level 3 - interference guards' -Tag Level3, E2E {
    It 'sees real keyboard input from the player' {
        Write-Host '    >>> Tap the Shift key a few times now (Shift types nothing)...' -ForegroundColor Yellow
        $seen = InModuleScope LotroMusic {
            $start = Get-Date
            $deadline = $start.AddSeconds(10)
            while ((Get-Date) -lt $deadline) {
                $s = Update-HumanInput
                if ($s.LastHumanInput -gt $start.AddMilliseconds(300)) { return $true }
                Start-Sleep -Milliseconds 100
            }
            $false
        }
        $seen | Should -BeTrue -Because 'GetLastInputInfo should report the Shift taps'
    }

    It 'stops typing, leaks no keys, and sends nothing when focus leaves the client' {
        # Needs a typed mode: a paste finishes before the focus thief fires.
        $working = @((Get-E2EState).workingTextModes)
        $mode = @('ScanCode', 'Unicode') | Where-Object { -not $working.Count -or $working -contains $_ } | Select-Object -First 1
        if (-not $mode) { Set-ItResult -Skipped -Because 'only the Paste text mode works on this client'; return }

        $w = InModuleScope LotroMusic { Find-LotroWindow }
        $nonce = InModuleScope LotroMusic { New-E2ENonce }
        $command = "/emote tunes up slowly and carefully, checking every string before the next song ($nonce)"
        $mark = InModuleScope LotroMusic { Get-ChatLogMark }

        # A small window that grabs focus 1.2s after LOTRO comes to the front
        # and records any keys that land in it.
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'STA'
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript({
            param ([IntPtr]$Lotro, [int]$DelayMs, [int]$HoldMs)
            Add-Type -AssemblyName System.Windows.Forms
            $deadline = (Get-Date).AddSeconds(20)
            while ([LotroMusic.Native]::GetForegroundWindow() -ne $Lotro -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 20 }
            Start-Sleep -Milliseconds $DelayMs
            $form = New-Object System.Windows.Forms.Form
            $form.Text = 'LotroMusic e2e focus test'
            $form.TopMost = $true
            $form.Width = 420; $form.Height = 120
            $box = New-Object System.Windows.Forms.TextBox
            $box.Multiline = $true; $box.Dock = 'Fill'
            $form.Controls.Add($box)
            $form.Add_Shown({ [void][LotroMusic.Native]::ForceForeground($form.Handle, 1000); [void]$box.Focus() })
            $timer = New-Object System.Windows.Forms.Timer
            $timer.Interval = $HoldMs
            $timer.Add_Tick({ $timer.Stop(); $form.Close() })
            $timer.Start()
            [System.Windows.Forms.Application]::Run($form)
            $box.Text
        }).AddArgument($w.Handle).AddArgument(1200).AddArgument(2500)
        $handle = $ps.BeginInvoke()

        try {
            $err = $null
            try {
                InModuleScope LotroMusic -Parameters @{ Command = $command; Window = $w; Mode = $mode } {
                    Invoke-ChatCommand -Command $Command -TextMode $Mode -Window $Window -KeyDelayMs 40
                }
            }
            catch { $err = $_ }
            $leaked = $ps.EndInvoke($handle) -join ''
        }
        finally { $ps.Dispose(); $rs.Dispose() }

        $err | Should -Not -BeNullOrEmpty -Because 'sending should stop when focus moves'
        "$err" | Should -BeLike '*Focus left the LOTRO window*'
        $leaked | Should -BeNullOrEmpty -Because 'no keys may land in the window that took focus'

        if ($verifyBy -eq 'ChatLog') {
            InModuleScope LotroMusic -Parameters @{ Nonce = $nonce; Mark = $mark } {
                Watch-ChatLog -Pattern $Nonce -Mark $Mark -TimeoutSeconds 3
            } | Should -BeNullOrEmpty -Because 'the interrupted command must not have been sent'
        }

        Write-Host '    >>> The LOTRO chat box may still hold the partial text. Clear and close it in game,' -ForegroundColor Yellow
        Read-Host  '        then press Enter here to continue'
    }
}

Describe 'Level 4 - instrument equip' -Tag Level4, E2E {
    It 'hotbar key equips the configured instrument (confirmed by bridge status)' -Skip {
    }
}

Describe 'Level 5 - play' -Tag Level5, E2E {
    It '/play _e2e\scale-<family> starts and ends on time' -Skip {
    }
    It 'plays the matching part of the duet fixture' -Skip {
    }
}

Describe 'Level 6 - queue' -Tag Level6, E2E {
    It 'plays a 3 song, 2 instrument playlist and logs it' -Skip {
    }
}

Describe 'Level 7 - recovery' -Tag Level7, E2E {
    It 'alt-tab mid test aborts cleanly' -Skip {
    }
    It 'client closed mid test reports a clear error' -Skip {
    }
}
