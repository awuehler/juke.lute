#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Offline tests for quickslot keys and Set-LotroInstrument. No game
    client needed: key presses, music mode, and the chat log are mocked.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest
    $config = [pscustomobject]@{
        delivery   = [pscustomobject]@{ keystrokes = [pscustomobject]@{
                enabled = $true; textMode = 'ScanCode'; allowList = @('/music'); minSecondsBetweenSends = 0
                userInputQuietSeconds = 0; idleStopMinutes = 10
            } }
        music      = [pscustomobject]@{ on = '/music'; off = '/music off' }
        quickslots = @(
            [pscustomobject]@{ key = 'Ctrl+6'; label = 'Bow'; kind = 'other' }
            [pscustomobject]@{ key = 'ctrl + 7'; label = 'Lute'; kind = 'instrument' }
            [pscustomobject]@{ key = 'Ctrl+-'; label = 'Bassoon'; kind = 'instrument' }
            [pscustomobject]@{ key = 'Ctrl+='; label = 'Bassoon'; kind = 'instrument' }
        )
    }
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Key chords' -Tag Offline {
    It '<Key> is <Name>, scan 0x<Hex>' -ForEach @(
        @{ Key = 'Ctrl+6'; Name = 'Ctrl+6'; Hex = '07' }
        @{ Key = 'Ctrl+7'; Name = 'Ctrl+7'; Hex = '08' }
        @{ Key = 'Ctrl+8'; Name = 'Ctrl+8'; Hex = '09' }
        @{ Key = 'Ctrl+9'; Name = 'Ctrl+9'; Hex = '0A' }
        @{ Key = 'Ctrl+0'; Name = 'Ctrl+0'; Hex = '0B' }
        @{ Key = 'Ctrl+-'; Name = 'Ctrl+-'; Hex = '0C' }
        @{ Key = 'Ctrl+='; Name = 'Ctrl+='; Hex = '0D' }
        @{ Key = 'control + 7'; Name = 'Ctrl+7'; Hex = '08' }
        @{ Key = 'alt+shift+f2'; Name = 'Shift+Alt+F2'; Hex = '3C' }
        @{ Key = 'q'; Name = 'Q'; Hex = '10' }
    ) {
        InModuleScope LotroMusic -Parameters $_ {
            $c = ConvertTo-KeyChord $Key
            $c.Name | Should -Be $Name
            '{0:X2}' -f $c.Scan | Should -Be $Hex
        }
    }

    It 'Ctrl is scan 0x1D' {
        InModuleScope LotroMusic { (ConvertTo-KeyChord 'Ctrl+6').Modifiers | Should -Be @(0x1D) }
    }

    It 'rejects <Key>' -ForEach @(@{ Key = 'Ctrl+Space' }, @{ Key = 'Win+1' }, @{ Key = 'Ctrl+Enter' }) {
        InModuleScope LotroMusic -Parameters $_ { { ConvertTo-KeyChord $Key } | Should -Throw '*Unsupported key*' }
    }
}

Describe 'Quickslot lookup' -Tag Offline {
    It 'finds a slot by label or by key, and normalizes the key' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            (Resolve-LotroQuickslot -Name lute).Key | Should -Be 'Ctrl+7'
            (Resolve-LotroQuickslot -Name 'Ctrl+=').Label | Should -Be 'Bassoon'
        }
    }

    It 'refuses a label that two slots share' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            { Resolve-LotroQuickslot -Name Bassoon } | Should -Throw '*Several quickslots*Ctrl+-, Ctrl+=*'
        }
    }

    It 'matches a unique part of a full item name, and refuses a part two names share' {
        InModuleScope LotroMusic {
            Mock Get-LotroConfig { [pscustomobject]@{ quickslots = @(
                        [pscustomobject]@{ key = 'Ctrl+-'; label = 'Summer Celebration Bassoon'; kind = 'instrument' }
                        [pscustomobject]@{ key = 'Ctrl+='; label = 'Lonely Mountain Bassoon'; kind = 'instrument' }
                        [pscustomobject]@{ key = 'Ctrl+9'; label = 'Lonely Mountain Fiddle'; kind = 'instrument' }
                    ) } }
            (Resolve-LotroQuickslot -Name summer).Key | Should -Be 'Ctrl+-'
            (Resolve-LotroQuickslot -Name 'lonely mountain bassoon').Key | Should -Be 'Ctrl+='
            { Resolve-LotroQuickslot -Name bassoon } | Should -Throw '*Several quickslots*'
            { Resolve-LotroQuickslot -Name 'Lonely Mountain' } | Should -Throw '*Several quickslots*'
        }
    }

    It 'refuses an unknown name' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            { Resolve-LotroQuickslot -Name Harp } | Should -Throw '*No quickslot*'
        }
    }

    It '-Unequip picks the "other" slot' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            (Resolve-LotroQuickslot -Unequip).Label | Should -Be 'Bow'
        }
    }

    It 'says how to set up quickslots when there are none' {
        InModuleScope LotroMusic {
            Mock Get-LotroConfig { [pscustomobject]@{ quickslots = @() } }
            { Resolve-LotroQuickslot -Name Lute } | Should -Throw '*No quickslots are set up*'
        }
    }

    It 'rejects a bad kind' {
        InModuleScope LotroMusic {
            Mock Get-LotroConfig { [pscustomobject]@{ quickslots = @([pscustomobject]@{ key = 'Ctrl+1'; label = 'X'; kind = 'weapon' }) } }
            { @(Get-LotroQuickslot) } | Should -Throw "*kind must be*"
        }
    }
}

Describe 'Invoke-LotroHotkey guards' -Tag Offline {
    It 'only sends configured quickslot keys' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { throw 'past the check' }
            { Invoke-LotroHotkey -Key 'Ctrl+1' } | Should -Throw '*not a configured quickslot*'
            { Invoke-LotroHotkey -Key 'Ctrl+7' } | Should -Throw '*past the check*'
        }
    }

    It 'sends nothing while keystroke sending is off' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            $off = $Config | ConvertTo-Json -Depth 6 | ConvertFrom-Json
            $off.delivery.keystrokes.enabled = $false
            Mock Get-LotroConfig { $off }
            Mock Find-LotroWindow { throw 'past the check' }
            $saved = $env:LOTROMUSIC_KEYSTROKES
            try {
                $env:LOTROMUSIC_KEYSTROKES = $null
                { Invoke-LotroHotkey -Key 'Ctrl+7' } | Should -Throw '*Keystroke sending is off*'
            }
            finally { $env:LOTROMUSIC_KEYSTROKES = $saved }
        }
    }
}

Describe 'Set-LotroInstrument' -Tag Offline {
    BeforeEach {
        InModuleScope LotroMusic { $script:steps = [Collections.Generic.List[string]]::new() }
    }

    It '<Case>' -ForEach @(
        @{ Case = 'equips: leaves music mode, presses the key, checks with /music, leaves music mode'
            Name = 'Lute'; Unequip = $false; HasInstrument = $true; Throws = $null; Equipped = $true
            Steps = @('Off', 'key Ctrl+7', 'On', 'Off') }
        @{ Case = 'unequips: the bow takes the ranged slot, so /music reports no instrument'
            Name = $null; Unequip = $true; HasInstrument = $false; Throws = $null; Equipped = $false
            Steps = @('Off', 'key Ctrl+6', 'On') }
        @{ Case = 'throws when the instrument key leaves no instrument equipped'
            Name = 'Lute'; Unequip = $false; HasInstrument = $false; Throws = '*Pressed Ctrl+7 (Lute) but the game says no instrument*'
            Steps = @('Off', 'key Ctrl+7', 'On') }
        @{ Case = 'throws when an instrument is still equipped after unequip'
            Name = $null; Unequip = $true; HasInstrument = $true; Throws = '*still equipped*'
            Steps = @('Off', 'key Ctrl+6', 'On', 'Off') }
    ) {
        InModuleScope LotroMusic -Parameters (@{ Config = $config } + $_) {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Invoke-LotroHotkey { $script:steps.Add("key $Key"); [pscustomobject]@{ Key = $Key; SentAt = Get-Date } }
            Mock Set-LotroMusicMode {
                $script:steps.Add($Mode)
                if ($Mode -eq 'On' -and -not $HasInstrument) { throw "No instrument equipped: the game replied 'x'." }
                [pscustomobject]@{ Mode = $Mode }
            }
            $call = if ($Unequip) { { Set-LotroInstrument -Unequip -SettleMs 0 } } else { { Set-LotroInstrument $Name -SettleMs 0 } }
            if ($Throws) {
                $call | Should -Throw $Throws
            }
            else {
                $r = & $call
                $r.InstrumentEquipped | Should -Be $Equipped
                $r.Ok | Should -BeTrue
            }
            @($script:steps) | Should -Be $Steps
        }
    }

    It '-NoAssert reports a failed check instead of throwing' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { [pscustomobject]@{ Line = '[12/19 08:00:01 PM] You cannot do that.' } }
            Mock Invoke-LotroHotkey { [pscustomobject]@{ Key = $Key; SentAt = Get-Date } }
            Mock Set-LotroMusicMode { if ($Mode -eq 'On') { throw 'No instrument equipped: x' } }
            $r = Set-LotroInstrument Lute -SettleMs 0 -NoAssert
            $r.Ok | Should -BeFalse
            $r.InstrumentEquipped | Should -BeFalse
            $r.ChatLines | Should -Be @('[12/19 08:00:01 PM] You cannot do that.')
        }
    }

    It 'presses again after "Cooldown timer not expired", then succeeds' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Start-Sleep { }
            Mock Write-Host { }
            $script:presses = 0
            Mock Invoke-LotroHotkey { $script:presses++; [pscustomobject]@{ Key = $Key; SentAt = Get-Date } }
            Mock Read-ChatLogSince { if ($script:presses -eq 1) { [pscustomobject]@{ Line = '[12/19 01:32:33 PM] Cooldown timer not expired.' } } }
            Mock Set-LotroMusicMode { if ($Mode -eq 'On' -and $script:presses -lt 2) { throw 'No instrument equipped: x' } }
            $r = Set-LotroInstrument Lute -SettleMs 0
            $r.Ok | Should -BeTrue
            $r.Attempts | Should -Be 2
            $r.CooldownSeen | Should -BeTrue
            Should -Invoke Start-Sleep -ParameterFilter { $Seconds -eq 10 } -Times 1 -Exactly
        }
    }

    It 'gives up after maxTries and says the cooldown is why' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Start-Sleep { }
            Mock Write-Host { }
            Mock Invoke-LotroHotkey { [pscustomobject]@{ Key = $Key; SentAt = Get-Date } }
            Mock Read-ChatLogSince { [pscustomobject]@{ Line = '[12/19 01:32:33 PM] Cooldown timer not expired.' } }
            Mock Set-LotroMusicMode { if ($Mode -eq 'On') { throw 'No instrument equipped: x' } }
            { Set-LotroInstrument Lute -SettleMs 0 } | Should -Throw '*Cooldown timer not expired*after 3 tries*'
            Should -Invoke Invoke-LotroHotkey -Times 3 -Exactly
        }
    }

    It 'does not retry when there was no cooldown line' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Invoke-LotroHotkey { [pscustomobject]@{ Key = $Key; SentAt = Get-Date } }
            Mock Set-LotroMusicMode { if ($Mode -eq 'On') { throw 'No instrument equipped: x' } }
            $r = Set-LotroInstrument Lute -SettleMs 0 -NoAssert
            $r.Attempts | Should -Be 1
            Should -Invoke Invoke-LotroHotkey -Times 1 -Exactly
        }
    }

    It 'waits out a quickslot''s own cooldownSeconds before pressing it again' {
        InModuleScope LotroMusic {
            Mock Start-Sleep { }
            Mock Write-Host { }
            $slot = [pscustomobject]@{ Key = 'Ctrl+6'; Label = 'Bow'; CooldownSeconds = 20 }
            $script:QuickslotPressedAt['Ctrl+6'] = (Get-Date).AddSeconds(-5)
            Wait-QuickslotCooldown -Slot $slot
            Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Milliseconds -gt 14000 -and $Milliseconds -le 15000 }
            $script:QuickslotPressedAt['Ctrl+6'] = (Get-Date).AddSeconds(-30)
            Wait-QuickslotCooldown -Slot $slot
            Should -Invoke Start-Sleep -Times 1 -Exactly
            $script:QuickslotPressedAt.Remove('Ctrl+6')
        }
    }

    It 'passes other music mode errors through' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Time = Get-Date } }
            Mock Read-ChatLogSince { }
            Mock Invoke-LotroHotkey { [pscustomobject]@{ Key = $Key; SentAt = Get-Date } }
            Mock Set-LotroMusicMode { if ($Mode -eq 'On') { throw 'Could not bring the LOTRO window to the front' } }
            { Set-LotroInstrument Lute -SettleMs 0 } | Should -Throw '*front*'
        }
    }

    It 'presses nothing with -WhatIf' {
        InModuleScope LotroMusic -Parameters @{ Config = $config } {
            Mock Get-LotroConfig { $Config }
            Mock Invoke-LotroHotkey { throw 'should not press' }
            Mock Set-LotroMusicMode { throw 'should not send' }
            Set-LotroInstrument Lute -WhatIf | Should -BeNullOrEmpty
        }
    }
}
