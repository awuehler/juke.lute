#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    End-to-end levels 0-9 against a live, attended LOTRO client.
    Run through Invoke-LotroE2E (which enforces level order and switches
    keystroke sending on only for the run):
        Invoke-LotroE2E              # offline tests + levels 0-3
        Invoke-LotroE2E -Level 4,5   # offline tests + emotes and music mode

.NOTES
    Levels 0-5 are built (step 1 and its emote/music extension); 6-9 are
    marked -Skip until their build steps land (see
    my.tools\notes_control.md, "End To End Tests"). Levels 4 and 5 ask
    you questions at the console.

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
            # The game can log one event twice, up to a second apart; fold those
            # echoes (see Remove-ChatEcho). A real double send is 2+ seconds apart.
            InModuleScope LotroMusic -Parameters @{ Mark = $mark } { @(Remove-ChatEcho -Lines @(Read-ChatLogSince -Mark $Mark).Line) }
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
                # The typing guard counts keys held down, not mouse moves.
                if (Get-KeyboardActive) { return $true }
                Start-Sleep -Milliseconds 20
            }
            $false
        }
        $seen | Should -BeTrue -Because 'the typing guard (GetAsyncKeyState) should see the Shift taps'

        # The next test sends keys, which the guard holds back while keys are
        # still being pressed: tell the player to stop and wait for quiet.
        Write-Host '    >>> Got it. Stop tapping now; hands off the keyboard.' -ForegroundColor Yellow
        $quiet = InModuleScope LotroMusic {
            $deadline = (Get-Date).AddSeconds(20)
            $quietSince = Get-Date
            while ((Get-Date) -lt $deadline) {
                if (Get-KeyboardActive) { $quietSince = Get-Date }
                if (((Get-Date) - $quietSince).TotalSeconds -ge 3) { return $true }
                Start-Sleep -Milliseconds 20
            }
            $false
        }
        $quiet | Should -BeTrue -Because 'the keyboard should go quiet once the player stops tapping'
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

Describe 'Level 4 - emote list and long emotes' -Tag Level4, E2E {
    BeforeAll {
        $sample = if ($e2e.scanSample) { @($e2e.scanSample) } else { @('wave', 'bow', 'jump') }
        $longEmote = if ($e2e.longEmote) { $e2e.longEmote } else { 'dance' }
        $interruptEmote = if ($e2e.interruptEmote) { $e2e.interruptEmote } else { 'wave' }
        # Capped dances run 200 or 400 s; the test stops waiting sooner.
        $longMax = if ($null -ne $e2e.longEmoteMaxSeconds) { [int]$e2e.longEmoteMaxSeconds } else { 60 }
        $mode = Get-E2ETextMode
    }

    It 'scans a sample of emotes and classifies every reply' {
        if ($verifyBy -ne 'ChatLog') { Set-ItResult -Skipped -Because 'needs chat log verification'; return }
        $script:scan = @(Get-LotroEmote -Name $sample -Scan -Force -TextMode $mode)
        foreach ($s in $script:scan) { Write-Host ("    {0,-12} {1,-10} {2}" -f $s.Name, $s.Status, $s.Reply) }
        Save-E2EState @{ emoteScan = @($script:scan | ForEach-Object { "$($_.Name)=$($_.Status)" }) }
        $script:scan | Where-Object Status -eq 'NoReply' | ForEach-Object Name | Should -BeNullOrEmpty -Because 'every emote should get a reply the module recognizes'
        ($script:scan | Where-Object Name -eq 'wave').Status | Should -Be 'Available'
    }

    It 'does not report a locked emote as delivered' {
        if ($verifyBy -ne 'ChatLog') { Set-ItResult -Skipped -Because 'needs chat log verification'; return }
        $locked = $script:scan | Where-Object Status -eq 'Locked' | Select-Object -First 1
        if (-not $locked) { Set-ItResult -Inconclusive -Because "no locked emote in the sample ($($sample -join ', ')); add one to scanSample"; return }
        $r = Send-LotroEmote $locked.Name -TextMode $mode -Verify ChatLog -TimeoutSeconds $e2e.timeoutSeconds
        $r.Verified | Should -BeFalse
        $r.Status | Should -Be 'Locked'
    }

    It 'times the long emote with the player watching' {
        Write-Host "    >>> /$longEmote will play. Watch your character and press Enter here when it stops (L + Enter if it loops). The test stops waiting after $longMax s." -ForegroundColor Yellow
        $m = Measure-LotroEmote $longEmote -TextMode $mode -TimeoutSeconds $e2e.timeoutSeconds -MaxSeconds $longMax
        $m | Should -Not -BeNullOrEmpty -Because "/$longEmote should play (see the line above for the game's reply)"
        if ($m.Skipped) { Set-ItResult -Inconclusive -Because 'you answered S (skip), so nothing was timed; run level 4 again to time it'; return }
        Write-Host "    $longEmote : $($m.Seconds) s, loops: $($m.Loops), capped: $($m.Capped)"
        Save-E2EState @{ longEmote = $longEmote; longEmoteSeconds = $m.Seconds; longEmoteLoops = $m.Loops; longEmoteCapped = $m.Capped }
        $m.Seconds | Should -BeGreaterThan 0
    }

    It 'records what a second emote does in the middle of a long one' {
        $first = Send-LotroEmote $longEmote -TextMode $mode -Verify $verifyBy -TimeoutSeconds $e2e.timeoutSeconds
        $first.Verified | Should -BeTrue
        Start-Sleep -Seconds 2
        $second = Send-LotroEmote $interruptEmote -TextMode $mode -Verify $verifyBy -TimeoutSeconds $e2e.timeoutSeconds
        $cut = (Read-Host "    >>> Did /$interruptEmote cut /$longEmote short? (y/n)") -match '^\s*y'
        Write-Host "    /$interruptEmote during /$longEmote : $($second.Status); cut short: $cut"
        Save-E2EState @{ interruptStatus = $second.Status; interruptCutsLong = $cut }
        $second.Status | Should -BeIn @('Available', 'Busy') -Because 'the game either plays the second emote or says it is busy'
    }
}

Describe 'Level 5 - music mode' -Tag Level5, E2E {
    BeforeAll {
        $mode = Get-E2ETextMode
        $script:musicOn = $false
        Write-Host '    >>> Equip an instrument in the ranged slot, close the chat box, then press Enter here.' -ForegroundColor Yellow
        Read-Host '       ' | Out-Null
    }

    AfterAll {
        # Never leave the character in music mode, even after a failure.
        if ($script:musicOn) { try { Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null } catch { Write-Warning "Could not leave music mode: $_" } }
    }

    It 'starts from a known state (leaves music mode first)' {
        Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null
    }

    It '/music enters music mode' {
        $script:musicOn = $true
        $r = Set-LotroMusicMode On -Verify Manual -TextMode $mode
        $r.Confirmed | Should -BeTrue -Because 'the character should hold the instrument in music mode'
    }

    It '/music off leaves music mode' {
        $r = Set-LotroMusicMode Off -Verify Manual -TextMode $mode
        $r.Confirmed | Should -BeTrue -Because 'the character should put the instrument away'
        $script:musicOn = $false
    }
}

Describe 'Level 6 - instrument equip' -Tag Level6, E2E {
    BeforeAll {
        $mode = Get-E2ETextMode
        $slots = @(InModuleScope LotroMusic { Get-LotroQuickslot })
        $wanted = @($e2e.instrumentSample | Where-Object { $_ })
        $script:instruments = @(if ($wanted.Count) {
                foreach ($w in $wanted) { InModuleScope LotroMusic -Parameters @{ N = $w } { Resolve-LotroQuickslot -Name $N } }
            }
            else { $slots | Where-Object Kind -eq 'instrument' })
        $script:unequipOk = $false
        Write-Host "    >>> Quickslots: $(($slots | ForEach-Object { "$($_.Label) $($_.Key)" }) -join ', ')" -ForegroundColor Yellow
        Write-Host '    >>> Keep the hotbar with those keys visible, close the chat box, then press Enter here.' -ForegroundColor Yellow
        Read-Host '       ' | Out-Null
    }

    AfterAll {
        try { Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null } catch { Write-Warning "Could not leave music mode: $_" }
    }

    It 'the "other" quickslot replaces the instrument (unequip)' {
        $r = Set-LotroInstrument -Unequip -Verify ChatLog -TextMode $mode -NoAssert
        Write-Host "    $($r.Label) $($r.Key): instrument equipped after: $($r.InstrumentEquipped); chat: $($r.ChatLines -join ' | ')"
        Save-E2EState @{ unequipKey = $r.Key; unequipLeavesInstrument = $r.InstrumentEquipped }
        $r.InstrumentEquipped | Should -BeFalse -Because "pressing $($r.Key) should put the $($r.Label) in the ranged slot in place of the instrument; if not, the swap route cannot unequip"
        $script:unequipOk = $true
    }

    It 'each instrument quickslot equips an instrument (unequipping between them)' {
        if (-not $script:unequipOk) { Set-ItResult -Skipped -Because 'unequip did not work, so equipping cannot be told apart'; return }
        if (-not $script:instruments.Count) { Set-ItResult -Inconclusive -Because 'no instrument quickslots configured'; return }
        $failed = @()
        $seen = @()
        $first = $true
        foreach ($s in $script:instruments) {
            # The bow is already on after the unequip test; pressing it again only hits its cooldown.
            if (-not $first) { [void](Set-LotroInstrument -Unequip -Verify None -TextMode $mode) }
            $first = $false
            $r = Set-LotroInstrument $s.Key -Verify ChatLog -TextMode $mode -NoAssert
            Write-Host ("    {0,-8} {1,-7} equipped: {2}" -f $r.Label, $r.Key, $r.InstrumentEquipped)
            $seen += "$($r.Label) $($r.Key)=$($r.InstrumentEquipped) tries=$($r.Attempts)"
            if (-not $r.InstrumentEquipped) { $failed += "$($r.Label) ($($r.Key))" }
        }
        Save-E2EState @{ instrumentEquip = $seen }
        $failed | Should -BeNullOrEmpty -Because 'every instrument quickslot should equip its instrument'
    }

    It 'the character holds the instrument just equipped (you check)' {
        if (-not $script:unequipOk -or -not $script:instruments.Count) { Set-ItResult -Skipped -Because 'nothing equipped'; return }
        $s = $script:instruments[0]
        $r = Set-LotroInstrument $s.Key -Verify Manual -TextMode $mode
        $r.Confirmed | Should -BeTrue
    }

    It 'records what pressing the equipped instrument''s key again does' {
        if (-not $script:unequipOk -or -not $script:instruments.Count) { Set-ItResult -Skipped -Because 'nothing equipped'; return }
        $s = $script:instruments[0]
        $r = Set-LotroInstrument $s.Key -Verify ChatLog -TextMode $mode -NoAssert
        Write-Host "    $($s.Label) $($s.Key) pressed again: instrument equipped after: $($r.InstrumentEquipped); chat: $($r.ChatLines -join ' | ')"
        Save-E2EState @{ sameKeyAgainLeavesInstrument = $r.InstrumentEquipped }
        $r.InstrumentEquipped | Should -Not -BeNullOrEmpty
    }
}

Describe 'Level 7 - play' -Tag Level7, E2E {
    It '/play _e2e\scale-<family> starts and ends on time' -Skip {
    }
    It 'plays the matching part of the duet fixture' -Skip {
    }
}

Describe 'Level 8 - queue' -Tag Level8, E2E {
    It 'plays a 3 song, 2 instrument playlist and logs it' -Skip {
    }
}

Describe 'Level 9 - recovery' -Tag Level9, E2E {
    It 'alt-tab mid test aborts cleanly' -Skip {
    }
    It 'client closed mid test reports a clear error' -Skip {
    }
}
