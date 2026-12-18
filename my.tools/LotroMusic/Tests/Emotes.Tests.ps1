#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Offline tests for emote names, reply classification, scanning, timing,
    and music mode. No game client needed: sending and the chat log are
    mocked with lines copied from a real log (character name replaced).
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest
    $root = Split-Path $PSScriptRoot -Parent
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'emotes.json' -Tag Offline {
    BeforeAll { $data = Get-Content (Join-Path $root 'emotes.json') -Raw | ConvertFrom-Json }

    It 'parses, with unique names' {
        $data.names.Count | Should -BeGreaterThan 100
        ($data.names | Group-Object | Where-Object Count -gt 1) | Should -BeNullOrEmpty
    }

    It 'every name is a plain emote name' {
        $data.names | Where-Object { $_ -cnotmatch '^[a-z][a-z0-9_]*$' } | Should -BeNullOrEmpty
    }

    It 'every long emote is in the name list' {
        $data.long | Where-Object { $data.names -notcontains $_ } | Should -BeNullOrEmpty
    }

    It 'emote-durations.json names only catalog emotes, with positive times' {
        $shared = (Get-Content (Join-Path $root 'emote-durations.json') -Raw | ConvertFrom-Json).durations
        foreach ($p in $shared.PSObject.Properties) {
            $data.names | Should -Contain $p.Name
            $p.Value.seconds | Should -BeGreaterThan 0
        }
    }

    It 'every reply pattern is a valid regex' {
        foreach ($p in $data.replies.PSObject.Properties | Where-Object Name -ne '_comment') {
            { [regex]::new($p.Value) } | Should -Not -Throw
        }
    }
}

Describe 'Emote reply classification' -Tag Offline {
    It '<Why> -> <Status>' -ForEach @(
        @{ Why = 'a wave';                  Status = 'Available'; Lines = @('[12/16 07:05:56 PM] You wave to everyone.') }
        @{ Why = 'a doubled dance';         Status = 'Available'; Lines = @('[12/17 07:52:06 PM] You dance around.', '[12/17 07:52:06 PM] You dance around.') }
        @{ Why = 'a locked emote';          Status = 'Locked';    Lines = @('[12/16 07:06:00 PM] You are not able to use the jump emote... yet...') }
        @{ Why = 'an unknown command';      Status = 'Unknown';   Lines = @('[12/16 07:06:10 PM] Unknown Command') }
        @{ Why = 'a busy character';        Status = 'Busy';      Lines = @('[12/16 08:03:45 PM] You are too busy to do that right now.') }
        @{ Why = 'only other chat';         Status = 'NoReply';   Lines = @("[12/16 09:01:15 PM] Patron says, ''Oh! How lovely!''") }
        @{ Why = 'loot and xp lines';       Status = 'NoReply';   Lines = @('[12/16 09:04:54 PM] You have acquired: [4 Yule Festival Tokens].', "[12/16 09:04:54 PM] You've earned 60,800 XP for a total of 1 XP.") }
        @{ Why = 'a song start';            Status = 'NoReply';   Lines = @('[12/17 09:10:00 PM] You begin playing "Sleepy Maggie (2:02)."') }
        @{ Why = 'quest and event lines';   Status = 'NoReply';   Lines = @('[12/16 08:02:02 PM] You have participated in Yule Festival!', '[12/16 08:12:46 PM] You have set off some distracting fireworks', '[12/16 08:01:48 PM] You should return to the mayor, for you have now seen more than intended....') }
        @{ Why = 'a targeted emote';        Status = 'Available'; Lines = @('[12/17 09:12:00 PM] You wave good-bye to The Audience.') }
        @{ Why = 'no instrument';           Status = 'NoReply';   Lines = @("[12/17 07:51:41 PM] You can't play music without an equipped instrument.") }
        @{ Why = 'a refusal after noise';   Status = 'Locked';    Lines = @('[12/16 07:06:00 PM] You have been dismounted.', '[12/16 07:06:00 PM] You are not able to use the jump emote... yet...') }
        @{ Why = 'nothing at all';          Status = 'NoReply';   Lines = @() }
    ) {
        InModuleScope LotroMusic -Parameters @{ Lines = $Lines; Status = $Status } {
            (Get-EmoteReply -Lines $Lines).Status | Should -Be $Status
        }
    }
}

Describe 'Send-LotroEmote names and verification' -Tag Offline {
    BeforeAll {
        $config = [pscustomobject]@{ delivery = [pscustomobject]@{ keystrokes = [pscustomobject]@{
            textMode = 'ScanCode'; allowList = @('/emote') } } }
    }

    It 'sends catalog emote <Emote> that is not on the config allow-list' -ForEach @(
        @{ Emote = 'dance_elf2' }
        @{ Emote = '/Dance1' }
        @{ Emote = 'mood_happy' }
    ) {
        InModuleScope LotroMusic -Parameters @{ Emote = $Emote; Config = $config } {
            $script:sent = $null
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { $script:sent = $Command; [pscustomobject]@{ SentAt = Get-Date } }
            Send-LotroEmote $Emote | Out-Null
            $script:sent | Should -Be ('/' + $Emote.TrimStart('/').ToLowerInvariant())
        }
    }

    It 'lets a catalog emote through Invoke-ChatCommand''s own allow-list check' {
        # Regression: the scan reached the game for /bow but Invoke-ChatCommand
        # re-checked /jump against the config allow-list alone.
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { throw 'past the allow-list' }
            $saved = $env:LOTROMUSIC_KEYSTROKES
            $env:LOTROMUSIC_KEYSTROKES = '1'
            try {
                { Send-LotroEmote jump } | Should -Throw '*past the allow-list*'
                { Invoke-ChatCommand -Command '/dance_elf2' } | Should -Throw '*past the allow-list*'
                { Invoke-ChatCommand -Command '/quit' } | Should -Throw '*not on the allow-list*'
            }
            finally { $env:LOTROMUSIC_KEYSTROKES = $saved }
        }
    }

    It 'refuses a name that is neither in the catalog nor allow-listed' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Invoke-ChatCommand { throw 'should not send' }
            { Send-LotroEmote quit -WhatIf } | Should -Throw '*not on the allow-list*'
        }
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = 'wave; /quit' }
        @{ Name = 'dance-elf' }
        @{ Name = '1dance' }
    ) {
        { Send-LotroEmote $Name -WhatIf } | Should -Throw '*letters, digits, and underscores*'
    }

    It 'does not report a locked emote as delivered' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Offsets = @{ x = 0 }; Time = Get-Date } }
            Mock Get-ChatLogFile { 'x' }
            Mock Read-ChatLogSince { [pscustomobject]@{ Line = '[12/16 07:06:00 PM] You are not able to use the jump emote... yet...' } }
            $r = Send-LotroEmote jump -Verify ChatLog -TimeoutSeconds 1
            $r.Verified | Should -BeFalse
            $r.Status | Should -Be 'Locked'
            $r.Evidence | Should -BeLike '*jump emote*'
        }
    }

    It 'waits for the measured play time with -Wait' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Get-EmoteDuration { [pscustomobject]@{ seconds = 1.2; loops = $false } }
            $t = [Diagnostics.Stopwatch]::StartNew()
            Send-LotroEmote dance -Wait | Out-Null
            $t.Elapsed.TotalSeconds | Should -BeGreaterOrEqual 1.1
        }
    }
}

Describe 'Get-LotroEmote -Scan' -Tag Offline {
    It 'learns the character, classifies each emote, retries Busy once, and saves the cache' {
        InModuleScope LotroMusic -Parameters @{ CacheDir = (Join-Path $TestDrive 'cache') } {
            Mock Get-LotroPaths { [pscustomobject]@{ CachePath = $CacheDir } }
            $script:busyOnce = $true
            Mock Send-LotroEmote {
                if ($Text) {
                    return [pscustomobject]@{ Verified = $true; Evidence = '[12/17 08:00:00 PM] Tunesmith checks the emote list (e2e-abc123)' }
                }
                $status = switch ($Emote) {
                    'wave' { 'Available' }
                    'jump' { 'Locked' }
                    'dance' { if ($script:busyOnce) { $script:busyOnce = $false; 'Busy' } else { 'Available' } }
                }
                [pscustomobject]@{ Status = $status; Verified = $status -eq 'Available'; Evidence = "reply to $Emote" }
            }
            Mock Start-Sleep { }

            $r = @(Get-LotroEmote -Name wave, jump, dance -Scan -Force)
            ($r | Where-Object Name -eq 'wave').Status | Should -Be 'Available'
            ($r | Where-Object Name -eq 'jump').Status | Should -Be 'Locked'
            ($r | Where-Object Name -eq 'dance').Status | Should -Be 'Available'
            $r[0].Character | Should -Be 'Tunesmith'
            Should -Invoke Send-LotroEmote -Times 5 -Exactly   # probe + 3 emotes + 1 retry

            $saved = Get-Content (Join-Path $CacheDir 'emotes.json') -Raw | ConvertFrom-Json
            $saved.characters.Tunesmith.jump.status | Should -Be 'Locked'
        }
    }

    It 'lists NotScanned for emotes without results' {
        InModuleScope LotroMusic -Parameters @{ CacheDir = (Join-Path $TestDrive 'empty') } {
            Mock Get-LotroPaths { [pscustomobject]@{ CachePath = $CacheDir } }
            (Get-LotroEmote -Name yawn).Status | Should -Be 'NotScanned'
        }
    }
}

Describe 'Measure-LotroEmote' -Tag Offline {
    It 'saves the time until Enter, and loops when L is typed' {
        InModuleScope LotroMusic -Parameters @{ CacheDir = (Join-Path $TestDrive 'measure') } {
            Mock Get-LotroPaths { [pscustomobject]@{ CachePath = $CacheDir } }
            Mock Send-LotroEmote { [pscustomobject]@{ Verified = $true; Status = 'Available'; SentAt = (Get-Date).AddSeconds(-7); Evidence = 'You dance around.' } }
            Mock Write-Host { }
            Mock Read-Host { 'L' }
            $m = Measure-LotroEmote dance
            $m.Seconds | Should -BeGreaterOrEqual 7
            $m.Loops | Should -BeTrue
            (Get-EmoteDuration dance).loops | Should -BeTrue
        }
    }

    It 'times a list, skips locked and skipped emotes, averages repeats, and saves to the module file' {
        InModuleScope LotroMusic -Parameters @{ CacheDir = (Join-Path $TestDrive 'batch'); ModuleFile = (Join-Path $TestDrive 'emote-durations.json') } {
            Mock Get-LotroPaths { [pscustomobject]@{ CachePath = $CacheDir } }
            Mock Get-ModuleEmoteDurationPath { $ModuleFile }
            Mock Get-LotroEmote { foreach ($n in $Name) { [pscustomobject]@{ Name = $n; Status = $(if ($n -eq 'dance_man') { 'Locked' } else { 'Available' }) } } }
            $script:ago = @{ dance1 = 4; dance2 = 9 }
            Mock Send-LotroEmote { [pscustomobject]@{ Verified = $true; Status = 'Available'; SentAt = (Get-Date).AddSeconds(-$script:ago[$Emote]); Evidence = "You $Emote." } }
            $script:answers = [Collections.Queue]::new([string[]]@('', '', 'L', 'L'))
            Mock Read-Host { $script:answers.Dequeue() }
            Mock Write-Host { }

            $r = @(Measure-LotroEmote dance1, dance2, dance_man -Repeat 2 -SaveToModule)
            $r.Name | Should -Be @('dance1', 'dance2')
            ($r | Where-Object Name -eq 'dance1').Loops | Should -BeFalse
            ($r | Where-Object Name -eq 'dance2').Loops | Should -BeTrue
            ($r | Where-Object Name -eq 'dance2').Samples | Should -Be 2
            Should -Invoke Send-LotroEmote -Times 4 -Exactly

            $shared = (Get-Content $ModuleFile -Raw | ConvertFrom-Json).durations
            @($shared.PSObject.Properties.Name) | Should -Be @('dance1', 'dance2')
            $shared.dance2.seconds | Should -BeGreaterOrEqual 9
            (Get-Content $ModuleFile -Raw) | Should -Not -Match '[^\r]\n' -Because 'the repo uses CRLF'
        }
    }

    It 'falls back to the shared module durations when this machine has none' {
        InModuleScope LotroMusic -Parameters @{ CacheDir = (Join-Path $TestDrive 'nocache') } {
            Mock Get-LotroPaths { [pscustomobject]@{ CachePath = $CacheDir } }
            (Get-EmoteDuration dance).seconds | Should -BeGreaterThan 0
        }
    }
}

Describe 'Set-LotroMusicMode' -Tag Offline {
    BeforeAll {
        $config = [pscustomobject]@{
            delivery = [pscustomobject]@{ keystrokes = [pscustomobject]@{ textMode = 'ScanCode'; allowList = @('/music') } }
            music    = [pscustomobject]@{ on = '/music'; off = '/music off' }
        }
    }

    It 'sends <Expected> for <Mode>' -ForEach @(
        @{ Mode = 'On'; Expected = '/music' }
        @{ Mode = 'Off'; Expected = '/music off' }
    ) {
        InModuleScope LotroMusic -Parameters @{ Mode = $Mode; Expected = $Expected; Config = $config } {
            $script:sent = $null
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { $script:sent = $Command; [pscustomobject]@{ SentAt = Get-Date } }
            Set-LotroMusicMode $Mode -Verify None | Out-Null
            $script:sent | Should -Be $Expected
        }
    }

    It 'On sends <Expected> (/music toggles, so it resets first unless -NoReset)' -ForEach @(
        @{ NoReset = $false; Expected = @('/music off', '/music') }
        @{ NoReset = $true;  Expected = @('/music') }
    ) {
        InModuleScope LotroMusic -Parameters @{ NoReset = $NoReset; Expected = $Expected; Config = $config } {
            $script:sentAll = [Collections.Generic.List[string]]::new()
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { $script:sentAll.Add($Command); [pscustomobject]@{ SentAt = Get-Date } }
            Set-LotroMusicMode On -Verify None -NoReset:$NoReset | Out-Null
            @($script:sentAll) | Should -Be $Expected
        }
    }

    It 'fails clearly when the game reports no instrument' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Offsets = @{}; Time = Get-Date } }
            Mock Watch-ChatLog { [pscustomobject]@{ Line = "[12/17 07:51:41 PM] You can't play music without an equipped instrument." } }
            { Set-LotroMusicMode On } | Should -Throw '*No instrument equipped*'
        }
    }

    It 'passes when the game says nothing (music mode writes no chat line)' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Offsets = @{}; Time = Get-Date } }
            Mock Watch-ChatLog { $null }
            (Set-LotroMusicMode On).Mode | Should -Be 'On'
        }
    }
}
