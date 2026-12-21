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
    BeforeAll {
        $mode = Get-E2ETextMode
        $playSeconds = if ($e2e.playSeconds) { [int]$e2e.playSeconds } else { 15 }
        $paths = InModuleScope LotroMusic { Get-LotroPaths }
        $fixtureFolder = if ($e2e.fixtureFolder) { $e2e.fixtureFolder } else { '_e2e' }
        $fixtureDir = Join-Path $paths.MusicPath $fixtureFolder
        if (-not (Test-Path $fixtureDir)) { [void](New-Item -ItemType Directory -Path $fixtureDir) }
        Copy-Item (Join-Path $PSScriptRoot 'Fixtures\_e2e\*.abc') $fixtureDir -Force

        # One favs song per instrument the quickslots equip: single part, a
        # plain file name, the shortest one.
        $script:songs = @(foreach ($file in Get-ChildItem (Join-Path $paths.MusicPath '*\favs\*.abc') -File) {
                if ($file.Name -notmatch '^[A-Za-z0-9_().\-]+$') { continue }
                $h = InModuleScope LotroMusic -Parameters @{ P = $file.FullName } { ConvertFrom-AbcHeader -Path $P }
                if (@($h.Parts).Count -ne 1 -or -not $h.Duration) { continue }
                $si = Get-SongInstrument $h
                if ($si.Quickslot) { [pscustomobject]@{ Header = $h; Item = $si.Item; Slot = $si.Quickslot } }
            }) | Group-Object Item | ForEach-Object { $_.Group | Sort-Object { $_.Header.Duration } | Select-Object -First 1 }
        if ($e2e.playInstruments) { $script:songs = @($script:songs | Where-Object { $e2e.playInstruments -contains $_.Item -or $e2e.playInstruments -contains $_.Slot.Label }) }

        $saved = (Get-E2EState).playPathSeparator
        $script:sep = if ($saved) { $saved } else { $null }
        Write-Host '    >>> Close the chat box, stand somewhere quiet (songs are heard nearby), then press Enter here.' -ForegroundColor Yellow
        Read-Host '       ' | Out-Null
    }

    AfterAll {
        try { InModuleScope LotroMusic { if ($script:SongExpectedEnd) { Stop-LotroSong -Method MusicOff -Verify None -Force | Out-Null } } } catch { Write-Warning "Could not stop the song: $_" }
        try { Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null } catch { Write-Warning "Could not leave music mode: $_" }
    }

    It 'refuses a song whose instrument has no quickslot (nothing is sent)' {
        $harp = Join-Path $fixtureDir 'scale-harp.abc'
        if (InModuleScope LotroMusic { Find-InstrumentQuickslot -Item 'Basic Harp' }) { Set-ItResult -Inconclusive -Because 'a quickslot equips a Basic Harp'; return }
        { Send-PlayCommand $harp -Mode Keystrokes -TextMode $mode } | Should -Throw '*No quickslot equips Basic Harp*'
    }

    It 'finds a favs song for each instrument quickslot' {
        foreach ($s in $script:songs) { Write-Host ("    {0,-26} {1,-8} {2} ({3:m\:ss})" -f $s.Item, $s.Slot.Key, $s.Header.MusicPath, $s.Header.Duration) }
        $script:songs.Count | Should -BeGreaterThan 0 -Because 'favs folders should hold songs tuned for the quickslot instruments'
    }

    It 'plays the 10 s lute fixture to its end (finds the /play path form)' {
        $fixture = Join-Path $fixtureDir 'scale-lute.abc'
        $tries = if ($script:sep) { @($script:sep) } else { @('\', '/') }
        $r = $null
        foreach ($sep in $tries) {
            $r = Send-PlayCommand $fixture -Mode Keystrokes -PathSeparator $sep -TextMode $mode -NoAssert
            Write-Host "    $($r.Command): started $($r.Started); chat: $($r.ChatLines -join ' | ')"
            if ($r.Started) { $script:sep = $sep; break }
        }
        $r.Started | Should -BeTrue -Because 'the game should log You begin playing "E2E Scale Lute (0:10)."'
        Save-E2EState @{ playPathSeparator = $script:sep }
        $left = $r.ExpectedEnd.AddSeconds(3) - (Get-Date)
        if ($left.TotalMilliseconds -gt 0) { Start-Sleep -Milliseconds ([int]$left.TotalMilliseconds) }
        $ok = (Read-Host '    >>> Did the lute play a short scale and stop by itself? (y/n)') -match '^\s*y'
        Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null
        $ok | Should -BeTrue
    }

    It 'plays a favs song on each instrument and stops it early (the game logs the stop)' {
        if (-not $script:sep) { Set-ItResult -Skipped -Because 'no /play path form worked'; return }
        $results = @()
        $failed = @()
        foreach ($s in $script:songs) {
            $r = Send-PlayCommand $s.Header -Mode Keystrokes -PathSeparator $script:sep -TextMode $mode -NoAssert
            if (-not $r.Started) {
                $failed += "$($s.Item): no start line ($($r.ChatLines -join ' | '))"
                continue
            }
            $left = $r.SentAt.AddSeconds($playSeconds) - (Get-Date)
            if ($left.TotalMilliseconds -gt 0) { Start-Sleep -Milliseconds ([int]$left.TotalMilliseconds) }
            $stop = Stop-LotroSong -Method Key -Verify ChatLog -NoAssert -TextMode $mode
            Write-Host ("    {0,-26} {1}  stopped: {2}" -f $s.Item, $r.Title, $stop.Stopped)
            $results += "$($s.Item)=$($stop.Stopped)"
            if (-not $stop.Stopped) { $failed += "$($s.Item): no 'You stop playing your song.' line ($($stop.ChatLines -join ' | '))" }
        }
        Save-E2EState @{ playInterrupt = $results }
        $failed | Should -BeNullOrEmpty
    }

    It 'plays random solo songs that need at least two instruments, each checked, equipped, and announced' {
        if (-not $script:sep) { Set-ItResult -Skipped -Because 'no /play path form worked'; return }
        $count = if ($e2e.randomSongCount) { [int]$e2e.randomSongCount } else { 3 }
        $minItems = if ($e2e.randomSongMinInstruments) { [int]$e2e.randomSongMinInstruments } else { 2 }
        $seed = if ($null -ne $e2e.randomSongSeed) { [int]$e2e.randomSongSeed } else { Get-Random -Maximum 1000000 }
        $minLength = $playSeconds + 45

        # Draw the songs first. Until minItems instruments are in the list,
        # each pick skips the instruments already drawn.
        $picks = InModuleScope LotroMusic -Parameters @{ Seed = $seed; N = $count; Min = $minItems; Len = $minLength } {
            $rng = [Random]::new($Seed)
            $items = [Collections.Generic.List[string]]::new()
            for ($i = 0; $i -lt $N; $i++) {
                $skip = if (@($items | Select-Object -Unique).Count -lt $Min) { @($items) } else { @() }
                $pick = Select-RandomSoloSong -Random $rng -MinSeconds $Len -ExcludeItem $skip
                $items.Add($pick.Choice.Item)
                $pick
            }
        }
        $picks = @($picks)
        Write-Host "    seed $seed drew $($picks.Count) songs:"
        foreach ($pk in $picks) { Write-Host ("      {0,-26} {1,-8} {2}" -f $pk.Choice.Item, $pk.Choice.Slot.Key, $pk.Header.MusicPath) }
        Save-E2EState @{ randomSongs = @("seed $seed") + @($picks | ForEach-Object { $_.Header.MusicPath }) }
        $distinct = @($picks | ForEach-Object { $_.Choice.Item } | Select-Object -Unique)
        $distinct.Count | Should -BeGreaterOrEqual $minItems -Because "the draw should need at least $minItems instruments (got $($distinct -join ', '))"

        $failed = @()
        $n = 0
        foreach ($pk in $picks) {
            $n++
            $h = $pk.Header
            $c = $pk.Choice
            Write-Host ''
            Write-Host "    [$n/$($picks.Count)] $($c.Part.Title)"
            Write-Host "      tuned for: '$($c.Part.Instrument)' = $($c.Item); quickslot $($c.Slot.Label) ($($c.Slot.Key))"

            # Check: the header's instrument is the one the quickslot equips.
            $slotItem = InModuleScope LotroMusic -Parameters @{ S = $c.Slot } { (Resolve-InstrumentName $(if ($S.Item) { $S.Item } else { $S.Label })).Name }
            if ($slotItem -ne $c.Item) { $failed += "${n}: quickslot $($c.Slot.Key) equips $slotItem, not $($c.Item)"; continue }

            $eq = Set-LotroInstrument $c.Slot.Key -Verify ChatLog -TextMode $mode -NoAssert
            Write-Host "      equipped: $($eq.InstrumentEquipped) after $($eq.Attempts) press(es)$(if ($eq.CooldownSeen) { ', waited out a cooldown' })"
            if (-not $eq.InstrumentEquipped) { $failed += "${n}: pressing $($c.Slot.Key) did not equip the $($c.Item)"; continue }

            $mark = InModuleScope LotroMusic { Get-ChatLogMark }
            $r = Send-PlayCommand $h -Mode Keystrokes -NoEquip -Announce -PathSeparator $script:sep -TextMode $mode -NoAssert
            Write-Host "      before: $($r.AnnouncedBefore)"
            Write-Host "      $($r.Command): started $($r.Started)"
            Write-Host "      after:  $($r.AnnouncedAfter)"
            if (-not $r.Started) { $failed += "${n}: no start line ($($r.ChatLines -join ' | '))"; Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null; continue }

            $ok = (Read-Host "      >>> Is your character playing '$($c.Part.Title)' on the $($c.Item)? (y/n)") -match '^\s*y'
            $left = $r.SentAt.AddSeconds($playSeconds) - (Get-Date)
            if ($left.TotalMilliseconds -gt 0) { Start-Sleep -Milliseconds ([int]$left.TotalMilliseconds) }
            $stop = Stop-LotroSong -Method Key -Verify ChatLog -NoAssert -TextMode $mode
            if (-not $ok) { $failed += "${n}: you said the song or instrument was wrong" }

            # Order in the chat log: before line, start, after line, stop.
            $lines = @(InModuleScope LotroMusic -Parameters @{ M = $mark } { Remove-ChatEcho -Lines @(Read-ChatLogSince -Mark $M | ForEach-Object Line) })
            $at = {
                param($pattern)
                for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $pattern) { return $i } }
                -1
            }
            $iBefore = & $at ([regex]::Escape(($r.AnnouncedBefore -split ' ', 2)[1]))
            $iStart = & $at 'You begin playing "'
            $iAfter = if ($r.AnnouncedAfter) { & $at ([regex]::Escape(($r.AnnouncedAfter -split ' ', 2)[1])) } else { -1 }
            $iStop = & $at '^\[[^\]]+\] You stop playing your song'
            Write-Host "      chat log order: before $iBefore, start $iStart, after $iAfter, stop $iStop"
            if (-not ($iBefore -ge 0 -and $iStart -gt $iBefore -and $iAfter -gt $iStart -and $iStop -gt $iAfter)) {
                $failed += "${n}: chat log order before $iBefore, start $iStart, after $iAfter, stop $iStop (want rising, none -1)"
            }
            if (-not $stop.Stopped) { $failed += "${n}: no stop line; did the announcement stop the song?" }
        }
        $failed | Should -BeNullOrEmpty
    }
    It 'plays the duet fixture part tuned for the flute' {
        if (-not $script:sep) { Set-ItResult -Skipped -Because 'no /play path form worked'; return }
        if (-not (InModuleScope LotroMusic { Find-InstrumentQuickslot -Item 'Basic Flute' })) { Set-ItResult -Inconclusive -Because 'no quickslot equips a Basic Flute'; return }
        $r = Send-PlayCommand (Join-Path $fixtureDir 'duet-lute-flute.abc') -Instrument 'Basic Flute' -Mode Keystrokes -PathSeparator $script:sep -TextMode $mode -NoAssert
        Write-Host "    $($r.Command): started $($r.Started); $($r.StartLine)"
        $r.Part | Should -Be 2
        $r.Started | Should -BeTrue -Because 'the game should log the flute part title'
        $left = $r.ExpectedEnd.AddSeconds(3) - (Get-Date)
        if ($left.TotalMilliseconds -gt 0) { Start-Sleep -Milliseconds ([int]$left.TotalMilliseconds) }
        Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null
    }

    It 'shows the note keys, then hears you play notes on them' {
        $keys = @(Get-LotroNoteKey)
        $keys.Count | Should -BeGreaterThan 0 -Because 'lotro.keymap should have MUSIC_ bindings in its MusicUI section'
        $cols = @($keys | ForEach-Object { @($_.Modifiers) -join '+' } | Select-Object -Unique)
        $rows = @($keys | ForEach-Object Dik | Select-Object -Unique)
        Write-Host ''
        Write-Host ('    {0,-8}' -f 'key') -NoNewline
        foreach ($col in $cols) { Write-Host ('{0,-10}' -f $(if ($col) { "$col+" } else { 'alone' })) -NoNewline }
        Write-Host ''
        foreach ($dik in $rows) {
            Write-Host ('    {0,-8}' -f $dik.Substring(4)) -NoNewline
            foreach ($col in $cols) {
                $k = @($keys | Where-Object { $_.Dik -eq $dik -and (@($_.Modifiers) -join '+') -eq $col })[0]
                Write-Host ('{0,-10}' -f $(if ($k) { $k.Note } else { '-' })) -NoNewline
            }
            Write-Host ''
        }
        Write-Host ''
        $slots = @(InModuleScope LotroMusic { Get-LotroQuickslot })
        $clash = @(foreach ($k in $keys) { $s = @($slots | Where-Object { $_.Key -eq $k.Key })[0]; if ($s) { "$($k.Key) ($($k.Note), quickslot $($s.Label))" } })
        if ($clash) {
            Write-Host "    These note keys are also quickslot keys: $($clash -join ', ')." -ForegroundColor Yellow
            Write-Host '    Avoid them, or press one on purpose to see whether music mode plays the note or swaps the item.' -ForegroundColor Yellow
        }

        try { Set-LotroMusicMode On -TextMode $mode | Out-Null }
        catch {
            $slot = @(InModuleScope LotroMusic { Get-LotroQuickslot } | Where-Object Kind -eq 'instrument')[0]
            if (-not $slot) { throw }
            [void](Set-LotroInstrument $slot.Key -Verify ChatLog -TextMode $mode)
            Set-LotroMusicMode On -TextMode $mode | Out-Null
        }
        $count = if ($e2e.noteKeyCount) { [int]$e2e.noteKeyCount } else { 6 }
        $seconds = if ($e2e.noteKeySeconds) { [int]$e2e.noteKeySeconds } else { 60 }
        Write-Host "    >>> Music mode is on. Click into the game and play $count notes from the table:" -ForegroundColor Yellow
        Write-Host "        a key alone, the same key with each modifier, then any. You have $seconds s." -ForegroundColor Yellow
        Write-Host '        Only keys pressed while a LOTRO window has focus count.' -ForegroundColor Yellow
        try {
            $all = @(InModuleScope LotroMusic -Parameters @{ K = $keys; N = $count; S = $seconds } {
                    Wait-NoteKeyPress -NoteKeys $K -Count $N -TimeoutSeconds $S -OnPress {
                        param($p)
                        $note = if ($p.Note) { $p.Note } else { '(no note on this key)' }
                        if ($p.InGame) { Write-Host ('      {0,-12} {1}' -f $p.Key, $note) }
                        else { Write-Host ('      {0,-12} {1}  NOT IN GAME (focus is on another window; not counted)' -f $p.Key, $note) -ForegroundColor Red }
                    }
                })
        }
        finally { Set-LotroMusicMode Off -Verify None -TextMode $mode | Out-Null }

        $presses = @($all | Where-Object InGame)
        $presses.Count | Should -Be $count -Because "you had $seconds s to play $count notes in the game window ($($all.Count - $presses.Count) pressed elsewhere)"
        @($presses | Where-Object Note).Count | Should -BeGreaterThan 0 -Because 'at least one key pressed should be a note key'
        $ok = InModuleScope LotroMusic { Read-YesNo '    >>> Did each note sound, with Shift one octave up and Ctrl the sharps, as the table says? (y/n)' }
        Save-E2EState @{ noteKeysConfirmed = $ok; noteKeysPlayed = @($presses | ForEach-Object { "$($_.Key)=$($_.Note)" }) }
        $ok | Should -BeTrue -Because 'if a modifier played the wrong row, swap its bit in config noteKeys.modifierBits'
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
