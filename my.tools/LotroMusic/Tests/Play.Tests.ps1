#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Offline tests for reading songs, pairing a song with the instrument
    quickslot it was tuned for, /play, and stopping a song. Uses the e2e
    fixtures as the Music folder; sending and the chat log are mocked.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest
    $music = Join-Path $PSScriptRoot 'Fixtures'
    $config = [pscustomobject]@{
        delivery   = [pscustomobject]@{ keystrokes = [pscustomobject]@{
                enabled = $true; textMode = 'ScanCode'; allowList = @('/music', '/play', '/emote'); minSecondsBetweenSends = 0
                userInputQuietSeconds = 0; idleStopMinutes = 10
            } }
        music      = [pscustomobject]@{ on = '/music'; off = '/music off' }
        play       = [pscustomobject]@{ pathSeparator = '\'; startTimeoutSeconds = 1 }
        quickslots = @(
            [pscustomobject]@{ key = 'Ctrl+6'; label = 'Bow'; kind = 'other' }
            [pscustomobject]@{ key = 'Ctrl+7'; label = 'Lute'; kind = 'instrument'; item = 'Lute of Ages' }
            [pscustomobject]@{ key = 'Ctrl+0'; label = 'Flute'; kind = 'instrument'; item = 'Basic Flute' }
            [pscustomobject]@{ key = 'Ctrl+9'; label = 'Violin'; kind = 'instrument'; item = 'Lonely Mountain Fiddle +1' }
            [pscustomobject]@{ key = 'Ctrl+='; label = 'Lonely Mountain Bassoon'; kind = 'instrument' }
        )
    }
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Reading song headers' -Tag Offline {
    It 'reads a one-part song: title, length, instrument, and its /play path' {
        InModuleScope LotroMusic -Parameters @{ Music = $music } {
            $h = ConvertFrom-AbcHeader -Path (Join-Path $Music '_e2e\scale-lute.abc') -MusicRoot $Music
            $h.MusicPath | Should -Be '_e2e\scale-lute'
            $h.Title | Should -Be 'E2E Scale Lute (0:10)'
            $h.Duration.TotalSeconds | Should -Be 10
            @($h.Parts).Count | Should -Be 1
            $h.Parts[0].Instrument | Should -Be 'Lute of Ages'
        }
    }

    It 'reads every part of a duet' {
        InModuleScope LotroMusic -Parameters @{ Music = $music } {
            $h = ConvertFrom-AbcHeader -Path (Join-Path $Music '_e2e\duet-lute-flute.abc') -MusicRoot $Music
            $h.Parts.Number | Should -Be @(1, 2)
            $h.Parts.Instrument | Should -Be @('Lute of Ages', 'Basic Flute')
            $h.Parts[1].Title | Should -Be 'E2E Duet - Basic Flute (0:10)'
        }
    }

    It 'has no /play path for a file outside the Music folder' {
        InModuleScope LotroMusic -Parameters @{ Music = $music } {
            $h = ConvertFrom-AbcHeader -Path (Join-Path $Music '_e2e\scale-lute.abc') -MusicRoot $TestDrive
            $h.MusicPath | Should -BeNullOrEmpty
            { Get-PlayCommand -Header $h } | Should -Throw '*not inside the LOTRO Music folder*'
        }
    }
}

Describe 'Instrument names' -Tag Offline {
    It '<In> is <Item>' -ForEach @(
        @{ In = 'Lute of Ages'; Item = 'Lute of Ages'; Variant = $null }
        @{ In = 'Travellers Trusty Fiddle'; Item = "Traveller's Trusty Fiddle"; Variant = $null }
        @{ In = "traveller's  trusty fiddle"; Item = "Traveller's Trusty Fiddle"; Variant = $null }
        @{ In = 'Lonely Mountain Fiddle +1'; Item = 'Lonely Mountain Fiddle'; Variant = '+1' }
        @{ In = 'Summer Celebration Bassoon'; Item = 'Summer Celebration Bassoon'; Variant = $null }
    ) {
        InModuleScope LotroMusic -Parameters $_ {
            $r = Resolve-InstrumentName $In
            $r.Name | Should -Be $Item
            $r.Variant | Should -Be $Variant
        }
    }

    It 'returns nothing for an unknown name' {
        InModuleScope LotroMusic { Resolve-InstrumentName 'Kazoo' | Should -BeNullOrEmpty }
    }
}

Describe 'Pairing a song with its quickslot' -Tag Offline {
    It 'finds the quickslot by its item, by its label, and for a +1 variant' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            (Find-InstrumentQuickslot -Item 'Lute of Ages').Key | Should -Be 'Ctrl+7'
            (Find-InstrumentQuickslot -Item 'Lonely Mountain Bassoon').Key | Should -Be 'Ctrl+='
            (Find-InstrumentQuickslot -Item 'Lonely Mountain Fiddle').Key | Should -Be 'Ctrl+9'
            Find-InstrumentQuickslot -Item 'Basic Harp' | Should -BeNullOrEmpty
            Find-InstrumentQuickslot -Item "Traveller's Trusty Fiddle" | Should -BeNullOrEmpty -Because 'a Fiddle family match is not the same instrument'
        }
    }

    It 'Get-SongInstrument lists each part with its quickslot' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            $r = @(Get-SongInstrument (Join-Path $Music '_e2e\duet-lute-flute.abc'))
            $r | ForEach-Object Item | Should -Be @('Lute of Ages', 'Basic Flute')  # $r.Item would be the array's own indexer
            $r.Quickslot.Key | Should -Be @('Ctrl+7', 'Ctrl+0')
        }
    }

    It 'picks the duet part for -Instrument (item or label), or else the first part with a quickslot' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            $h = ConvertFrom-AbcHeader -Path (Join-Path $Music '_e2e\duet-lute-flute.abc') -MusicRoot $Music
            (Select-SongPart -Header $h -Instrument 'Basic Flute').Part.Number | Should -Be 2
            (Select-SongPart -Header $h -Instrument 'Flute').Part.Number | Should -Be 2
            (Select-SongPart -Header $h).Part.Number | Should -Be 1
            { Select-SongPart -Header $h -Part 3 } | Should -Throw '*no part 3*'
            { Select-SongPart -Header $h -Instrument 'Lonely Mountain Bassoon' } | Should -Throw '*no part tuned for*'
        }
    }
}

Describe 'Building /play' -Tag Offline {
    It '<Why>' -ForEach @(
        @{ Why = 'backslash path, no part'; Sep = '\'; Part = 0; Sync = $false; Expected = '/play _e2e\scale-lute' }
        @{ Why = 'forward slash path'; Sep = '/'; Part = 0; Sync = $false; Expected = '/play _e2e/scale-lute' }
        @{ Why = 'part number and sync'; Sep = '\'; Part = 2; Sync = $true; Expected = '/play _e2e\scale-lute 2 sync' }
    ) {
        InModuleScope LotroMusic -Parameters $_ {
            $h = [pscustomobject]@{ Path = 'x'; MusicPath = '_e2e\scale-lute' }
            Get-PlayCommand -Header $h -Part $Part -Sync:$Sync -PathSeparator $Sep | Should -BeExactly $Expected
        }
    }

    It 'refuses a path with spaces' {
        InModuleScope LotroMusic {
            { Get-PlayCommand -Header ([pscustomobject]@{ Path = 'x'; MusicPath = 'my songs\a' }) } | Should -Throw '*spaces*'
        }
    }
}

Describe 'Send-PlayCommand' -Tag Offline {
    BeforeEach {
        InModuleScope LotroMusic { $script:steps = [Collections.Generic.List[string]]::new(); $script:SongExpectedEnd = $null }
    }

    It 'equips the instrument the song was tuned for, enters music mode, sends /play, and sees the start' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Set-LotroInstrument { $script:steps.Add("equip $Name") }
            Mock Set-LotroMusicMode { $script:steps.Add("music $Mode") }
            Mock Invoke-ChatCommand { $script:steps.Add($Command); [pscustomobject]@{ SentAt = Get-Date } }
            Mock Watch-ChatLog { [pscustomobject]@{ Line = '[12/19 02:00:00 PM] You begin playing "E2E Scale Lute (0:10)."' } } -ParameterFilter { $Pattern -eq 'You begin playing "E2E\ Scale\ Lute\ \(0:10\)\.?"' }
            $r = Send-PlayCommand '_e2e\scale-lute' -Mode Keystrokes
            @($script:steps) | Should -Be @('equip Ctrl+7', 'music On', '/play _e2e\scale-lute')
            $r.Started | Should -BeTrue
            $r.Item | Should -Be 'Lute of Ages'
            ($r.ExpectedEnd - $r.SentAt).TotalSeconds | Should -Be 10
            $script:SongExpectedEnd | Should -Not -BeNullOrEmpty
        }
    }

    It '-Announce posts a line before /play and one after the game says the song began' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Set-LotroInstrument { $script:steps.Add("equip $Name") }
            Mock Set-LotroMusicMode { $script:steps.Add("music $Mode") }
            Mock Invoke-ChatCommand { $script:steps.Add($Command); [pscustomobject]@{ SentAt = Get-Date } }
            Mock Watch-ChatLog { [pscustomobject]@{ Line = '[12/19 02:00:00 PM] You begin playing "E2E Scale Lute (0:10)."' } }
            $r = Send-PlayCommand '_e2e\scale-lute' -Mode Keystrokes -Announce
            @($script:steps) | Should -Be @('equip Ctrl+7', 'music On', '/emote is about to play scale-lute on the Lute of Ages', '/play _e2e\scale-lute', '/emote strikes up E2E Scale Lute (0:10)')
            $r.AnnouncedAfter | Should -Be '/emote strikes up E2E Scale Lute (0:10)'
        }
    }

    It '-Announce posts nothing after /play when the song does not start' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Set-LotroInstrument { }
            Mock Set-LotroMusicMode { }
            Mock Invoke-ChatCommand { $script:steps.Add($Command); [pscustomobject]@{ SentAt = Get-Date } }
            Mock Watch-ChatLog { }
            $r = Send-PlayCommand '_e2e\scale-lute' -Mode Keystrokes -Announce -NoAssert
            @($script:steps) | Should -Be @('/emote is about to play scale-lute on the Lute of Ages', '/play _e2e\scale-lute')
            $r.AnnouncedAfter | Should -BeNullOrEmpty
        }
    }

    It 'plays the flute part of the duet with its part number' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Set-LotroInstrument { $script:steps.Add("equip $Name") }
            Mock Set-LotroMusicMode { }
            Mock Invoke-ChatCommand { $script:steps.Add($Command); [pscustomobject]@{ SentAt = Get-Date } }
            Mock Watch-ChatLog { [pscustomobject]@{ Line = 'x' } }
            $r = Send-PlayCommand '_e2e\duet-lute-flute' -Instrument Flute -Mode Keystrokes
            @($script:steps) | Should -Be @('equip Ctrl+0', '/play _e2e\duet-lute-flute 2')
            $r.Title | Should -Be 'E2E Duet - Basic Flute (0:10)'
        }
    }

    It 'refuses a song with no quickslot for its instrument, before sending anything' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Set-LotroInstrument { throw 'should not equip' }
            Mock Invoke-ChatCommand { throw 'should not send' }
            { Send-PlayCommand '_e2e\scale-harp' -Mode Keystrokes } | Should -Throw '*No quickslot equips Basic Harp*'
        }
    }

    It 'says what the game wrote when the song does not start' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { [pscustomobject]@{ Line = '[12/19 02:00:00 PM] Could not find the file.' } }
            Mock Set-LotroInstrument { }
            Mock Set-LotroMusicMode { }
            Mock Invoke-ChatCommand { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Watch-ChatLog { }
            { Send-PlayCommand '_e2e\scale-lute' -Mode Keystrokes } | Should -Throw '*no ''You begin playing''*Could not find the file*'
            $r = Send-PlayCommand '_e2e\scale-lute' -Mode Keystrokes -NoAssert
            $r.Started | Should -BeFalse
        }
    }

    It 'Clipboard mode copies the /play line and sends nothing' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            Mock Set-Clipboard { $script:steps.Add("clip $Value") }
            Mock Invoke-ChatCommand { throw 'should not send' }
            $r = Send-PlayCommand '_e2e\scale-lute'
            @($script:steps) | Should -Be @('clip /play _e2e\scale-lute')
            $r.Command | Should -Be '/play _e2e\scale-lute'
        }
    }
}

Describe 'Stopping a song' -Tag Offline {
    It 'sends nothing when this module has no song playing' {
        InModuleScope LotroMusic {
            $script:SongExpectedEnd = $null
            Mock Invoke-LotroHotkey { throw 'should not press' }
            Mock Write-Warning { }
            Stop-LotroSong | Should -BeNullOrEmpty
        }
    }

    It 'presses the end song key, then leaves music mode' {
        InModuleScope LotroMusic {
            $script:steps = [Collections.Generic.List[string]]::new()
            $script:SongStartedAt = Get-Date
            $script:SongExpectedEnd = (Get-Date).AddMinutes(2)
            Mock Get-MusicEndSongKey { [pscustomobject]@{ Name = 'DIK_GRAVE'; Modifiers = [uint16[]]@(); Scan = [uint16]0x29 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Start-Sleep { }
            Mock Invoke-LotroHotkey { $script:steps.Add('end key'); [pscustomobject]@{ SentAt = Get-Date } } -ParameterFilter { $EndSong }
            Mock Set-LotroMusicMode { $script:steps.Add("music $Mode") }
            Mock Watch-ChatLog { [pscustomobject]@{ Line = '[12/19 02:04:57 PM] You stop playing your song.' } } -ParameterFilter { $Pattern -eq '^You stop playing your song' }
            $r = Stop-LotroSong
            @($script:steps) | Should -Be @('end key', 'music Off')
            $r.Stopped | Should -BeTrue
            $script:SongExpectedEnd | Should -BeNullOrEmpty
            $r.Method | Should -Be 'Key'
        }
    }

    It 'finds the stop line in the real log format, with its timestamp (Watch-ChatLog not mocked)' {
        InModuleScope LotroMusic {
            $script:steps = [Collections.Generic.List[string]]::new()
            $script:SongStartedAt = Get-Date
            $script:SongExpectedEnd = (Get-Date).AddMinutes(2)
            Mock Get-MusicEndSongKey { [pscustomobject]@{ Name = 'DIK_GRAVE'; Modifiers = [uint16[]]@(); Scan = [uint16]0x29 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { [pscustomobject]@{ File = 'x'; Line = '[12/19 04:41:00 PM] You stop playing your song.' } }
            Mock Invoke-LotroHotkey { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Set-LotroMusicMode { $script:steps.Add("music $Mode") }
            $r = Stop-LotroSong -WatchSeconds 1
            $r.Stopped | Should -BeTrue
            $r.StopLine | Should -Be '[12/19 04:41:00 PM] You stop playing your song.'
        }
    }
    It 'throws when no stop line appears, but still leaves music mode' {
        InModuleScope LotroMusic {
            $script:steps = [Collections.Generic.List[string]]::new()
            $script:SongStartedAt = Get-Date
            $script:SongExpectedEnd = (Get-Date).AddMinutes(2)
            Mock Get-MusicEndSongKey { [pscustomobject]@{ Name = 'DIK_GRAVE'; Modifiers = [uint16[]]@(); Scan = [uint16]0x29 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Watch-ChatLog { }
            Mock Invoke-LotroHotkey { [pscustomobject]@{ SentAt = Get-Date } }
            Mock Set-LotroMusicMode { $script:steps.Add("music $Mode") }
            { Stop-LotroSong } | Should -Throw '*no ''You stop playing your song.''*'
            @($script:steps) | Should -Be @('music Off')
        }
    }

    It 'reads the MusicEndSong key from lotro.keymap' {
        InModuleScope LotroMusic -Parameters @{ Home = $TestDrive } {
            Mock Get-LotroPaths { [pscustomobject]@{ LotroHome = $Home } }
            Set-Content (Join-Path $Home 'lotro.keymap') "  MusicUI`r`n    MusicEndSong [ Old [ 0 DIK_GRAVE ] ]`r`n    MUSIC_C3 [ Old [ 0 DIK_1 ] ]"
            $k = Get-MusicEndSongKey
            $k.Name | Should -Be 'DIK_GRAVE'
            '{0:X2}' -f $k.Scan | Should -Be '29'
            Set-Content (Join-Path $Home 'lotro.keymap') "    MusicEndSong [ Old [ 0 DIK_E ] 0x00000001 ]"
            { Get-MusicEndSongKey } | Should -Throw '*modifier*'
        }
    }

    It 'lets the hotkey sender press the end song key, which is not a quickslot' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Get-MusicEndSongKey { [pscustomobject]@{ Name = 'DIK_GRAVE'; Modifiers = [uint16[]]@(); Scan = [uint16]0x29 } }
            Mock Find-LotroWindow { throw 'past the check' }
            { Invoke-LotroHotkey -EndSong } | Should -Throw '*past the check*'
        }
    }
}

Describe 'Announcing a song in chat' -Tag Offline {
    It 'types only plain ASCII: accents dropped, other characters removed' {
        InModuleScope LotroMusic {
            $in = "Dvo$([char]0x159)$([char]0xE1)k $([char]0x2013) Humoresque`t No. 7"
            ConvertTo-ChatText $in | Should -Be 'Dvorak Humoresque No. 7'
            ConvertTo-ChatText ('x' * 300) -MaxLength 10 | Should -Be 'xxxxxxxxxx'
        }
    }

    It 'fills {file}, {title}, {instrument}, {duration}, and refuses a channel not on the allow-list' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            $h = Get-SongHeader '_e2e\scale-lute'
            $c = Select-SongPart -Header $h
            Format-SongAnnouncement -Channel '/emote' -Template '{file}|{title}|{instrument}|{duration}' -Header $h -Choice $c |
                Should -Be '/emote scale-lute|E2E Scale Lute (0:10)|Lute of Ages|0:10'
            { Format-SongAnnouncement -Channel '/shout' -Template '{title}' -Header $h -Choice $c } | Should -Throw '*allow-list*'
        }
    }
}

Describe 'Picking a random solo song' -Tag Offline {
    It 'only picks one-part songs whose instrument a quickslot equips' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            $picked = foreach ($seed in 1..25) { Select-RandomSoloSong -Seed $seed -ExcludeFolder @() }
            foreach ($s in $picked) {
                @($s.Header.Parts).Count | Should -Be 1
                $s.Choice.Slot | Should -Not -BeNullOrEmpty
            }
            @($picked | ForEach-Object { $_.Header.MusicPath } | Where-Object { $_ -match 'duet|harp|fiddle' }) | Should -BeNullOrEmpty
            @($picked | ForEach-Object { $_.Header.MusicPath } | Select-Object -Unique).Count | Should -BeGreaterThan 1
            (Select-RandomSoloSong -Seed 7 -ExcludeFolder @()).Header.MusicPath | Should -Be (Select-RandomSoloSong -Seed 7 -ExcludeFolder @()).Header.MusicPath
        }
    }

    It 'skips instruments already drawn, and one Random draws a repeatable series' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            foreach ($seed in 1..10) {
                $first = Select-RandomSoloSong -Seed $seed -ExcludeFolder @()
                $second = Select-RandomSoloSong -Seed $seed -ExcludeFolder @() -ExcludeItem $first.Choice.Item
                $second.Choice.Item | Should -Not -Be $first.Choice.Item
            }
            $draw = { $rng = [Random]::new(5); 1..3 | ForEach-Object { (Select-RandomSoloSong -Random $rng -ExcludeFolder @()).Header.MusicPath } }
            @(& $draw) | Should -Be @(& $draw)
            $all = @('Lute of Ages', 'Basic Flute', 'Lonely Mountain Fiddle', 'Lonely Mountain Bassoon')
            { Select-RandomSoloSong -Seed 1 -ExcludeFolder @() -ExcludeItem $all } | Should -Throw '*none was a solo song*'
        }
    }
    It 'skips the excluded folders and songs shorter than MinSeconds' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Music = $music } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ MusicPath = $Music } }
            { Select-RandomSoloSong -Seed 1 } | Should -Throw '*No `*.abc files*'
            { Select-RandomSoloSong -Seed 1 -ExcludeFolder @() -MinSeconds 60 } | Should -Throw '*none was a solo song*'
        }
    }
}

Describe 'Note keys' -Tag Offline {
    BeforeAll {
        $keymap = @(
            '  QuickslotUI'
            '  ['
            '    MUSIC_X9 [ Old [ 0 DIK_9 ] ]'
            '  ]'
            '  MusicUI'
            '  ['
            '    MusicEndSong [ Old [ 0 DIK_GRAVE ] ]'
            '    MUSIC_C3 [ Old [ 0 DIK_1 ] ]'
            '    MUSIC_C4 [ Old [ 0 DIK_1 ] 0x00000001 ]'
            '    MUSIC_Bb3 [ Old [ 0 DIK_7 ] 0x00000002 ]'
            '    MUSIC_E3 [ Old [ 0 DIK_E ] ]'
            '  ]'
            '  MapPanel'
            '    MUSIC_Y [ Old [ 0 DIK_8 ] ]'
        )
    }

    It 'reads the MusicUI section only, with modifiers from noteKeys.modifierBits' {
        InModuleScope LotroMusic -Parameters @{ Config = $config; Home = $TestDrive; Keymap = $keymap } {
            Mock Get-LotroConfig { $Config }
            Mock Get-LotroPaths { [pscustomobject]@{ LotroHome = $Home } }
            Set-Content (Join-Path $Home 'lotro.keymap') $Keymap
            $k = @(Get-LotroNoteKey)
            @($k | ForEach-Object { "$($_.Note)=$($_.Key)" }) | Should -Be @('C3=1', 'C4=Shift+1', 'Bb3=Ctrl+7', 'E3=E')
            @($k | ForEach-Object { '{0:X2}' -f $_.Vk }) | Should -Be @('31', '31', '37', '45')

            $swapped = [pscustomobject]@{ noteKeys = [pscustomobject]@{ modifierBits = [pscustomobject]@{ Ctrl = 1; Shift = 2 } } }
            Mock Get-LotroConfig { $swapped }
            @(Get-LotroNoteKey | ForEach-Object Key) | Should -Be @('1', 'Ctrl+1', 'Shift+7', 'E')
        }
    }
}

Describe 'Answering y/n after playing notes' -Tag Offline {
    It 'Read-YesNo asks again until the answer is y or n' {
        InModuleScope LotroMusic {
            $script:answers = [Collections.Generic.Queue[string]]::new([string[]]@('@$^&1234', '', 'No'))
            Mock Read-Host { $script:answers.Dequeue() }
            Mock Write-Host { }
            Read-YesNo 'Did it sound? (y/n)' | Should -BeFalse
            Should -Invoke Read-Host -Times 3 -Exactly
        }
    }

    It 'Read-YesNo returns true for y' {
        InModuleScope LotroMusic {
            Mock Read-Host { ' yes' }
            Read-YesNo 'q' | Should -BeTrue
        }
    }

    It 'Clear-ConsoleInput never throws' {
        InModuleScope LotroMusic { { Clear-ConsoleInput } | Should -Not -Throw }
    }

    It 'Wait-NoteKeyPress returns nothing and counts nothing when no key is pressed' {
        InModuleScope LotroMusic {
            $k = [pscustomobject]@{ Note = 'C3'; Key = '1'; Dik = 'DIK_1'; Modifiers = @(); Vk = 0x31 }
            @(Wait-NoteKeyPress -NoteKeys $k -Count 1 -TimeoutSeconds 0.2 -GameWindows ([IntPtr]12345)).Count | Should -Be 0
        }
    }
}
