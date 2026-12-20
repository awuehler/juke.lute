#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Offline tests for the send guards (allow-list, typing, idle stop,
    keystroke switch). No game client needed; input timing is mocked.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Assert-ChatCommandAllowed' -Tag Offline {
    BeforeAll {
        $allow = @('/play', '/emote', '/wave')
    }

    It 'accepts <Command>' -ForEach @(
        @{ Command = '/wave' }
        @{ Command = '/emote tunes up (e2e-1a2b3c)' }
        @{ Command = '/PLAY juke.lute\favs\Song' }
    ) {
        InModuleScope LotroMusic -Parameters @{ Command = $Command; Allow = $allow } {
            { Assert-ChatCommandAllowed -Command $Command -AllowList $Allow } | Should -Not -Throw
        }
    }

    It 'rejects <Why>' -ForEach @(
        @{ Why = 'a command not on the list'; Command = '/quit' }
        @{ Why = 'plain chat text';           Command = 'hello there' }
        @{ Why = 'a second line';             Command = "/wave`r`n/quit" }
        @{ Why = 'an empty command';          Command = '  ' }
        @{ Why = 'an overlong command';       Command = '/emote ' + ('x' * 300) }
    ) {
        InModuleScope LotroMusic -Parameters @{ Command = $Command; Allow = $allow } {
            { Assert-ChatCommandAllowed -Command $Command -AllowList $Allow } | Should -Throw
        }
    }
}

Describe 'Wait-InputQuiet' -Tag Offline {
    It 'returns once the player has been quiet long enough' {
        InModuleScope LotroMusic {
            Mock Get-InputIdleMs { 5000 }
            $script:LastOwnInputAt = [datetime]::MinValue
            $script:LastHumanInputAt = (Get-Date).AddSeconds(-5)
            { Wait-InputQuiet -QuietSeconds 2 -TimeoutSeconds 1 } | Should -Not -Throw
        }
    }

    It 'refuses while the player keeps typing' {
        InModuleScope LotroMusic {
            Mock Get-InputIdleMs { 0 }
            Mock Get-KeyboardActive { $true }
            Mock Get-HeldKeyName { 'LeftCtrl (0xA2)' }
            $script:LastOwnInputAt = [datetime]::MinValue
            { Wait-InputQuiet -QuietSeconds 2 -TimeoutSeconds 1 } | Should -Throw '*kept typing*held down: LeftCtrl (0xA2)*'
        }
    }

    It 'does not treat mouse movement as typing' {
        InModuleScope LotroMusic {
            # Input every moment (the mouse), but no key held down.
            Mock Get-InputIdleMs { 0 }
            Mock Get-KeyboardActive { $false }
            $script:LastOwnInputAt = [datetime]::MinValue
            { Wait-InputQuiet -QuietSeconds 0.3 -TimeoutSeconds 2 } | Should -Not -Throw
        }
    }

    It 'waits for the keyboard to go quiet, then sends' {
        InModuleScope LotroMusic {
            Mock Get-InputIdleMs { 0 }
            $script:keyUntil = (Get-Date).AddMilliseconds(500)
            Mock Get-KeyboardActive { (Get-Date) -lt $script:keyUntil }
            $script:LastOwnInputAt = [datetime]::MinValue
            $t = [Diagnostics.Stopwatch]::StartNew()
            { Wait-InputQuiet -QuietSeconds 0.3 -TimeoutSeconds 3 } | Should -Not -Throw
            $t.Elapsed.TotalSeconds | Should -BeGreaterOrEqual 0.75
        }
    }

    It 'does not count our own injected input as the player typing' {
        InModuleScope LotroMusic {
            # The last input happened 3s ago, exactly when we last sent keys.
            Mock Get-InputIdleMs { 3000 }
            $script:LastOwnInputAt = (Get-Date).AddSeconds(-3)
            $script:LastHumanInputAt = (Get-Date).AddSeconds(-30)
            { Wait-InputQuiet -QuietSeconds 2 -TimeoutSeconds 1 } | Should -Not -Throw
            $script:LastHumanInputAt | Should -BeLessThan (Get-Date).AddSeconds(-20)
        }
    }

    It 'refuses when nobody has touched the keyboard for the idle limit' {
        InModuleScope LotroMusic {
            Mock Get-InputIdleMs { 11 * 60 * 1000 }
            $script:LastOwnInputAt = [datetime]::MinValue
            $script:LastHumanInputAt = (Get-Date).AddMinutes(-11)
            { Wait-InputQuiet -QuietSeconds 2 -TimeoutSeconds 1 -IdleStopMinutes 10 } | Should -Throw '*attended use only*'
        }
    }
}

Describe 'Invoke-ChatCommand switch' -Tag Offline {
    It 'refuses to send keys while keystroke sending is off' {
        InModuleScope LotroMusic {
            $saved = $env:LOTROMUSIC_KEYSTROKES
            $env:LOTROMUSIC_KEYSTROKES = $null
            try {
                Mock Get-LotroConfig {
                    [pscustomobject]@{ delivery = [pscustomobject]@{ keystrokes = [pscustomobject]@{
                        enabled = $false; allowList = @('/wave'); minSecondsBetweenSends = 2
                        userInputQuietSeconds = 2; idleStopMinutes = 10 } } }
                }
                Mock Find-LotroWindow { throw 'should not be reached' }
                { Invoke-ChatCommand -Command '/wave' } | Should -Throw '*Keystroke sending is off*'
                Should -Invoke Find-LotroWindow -Times 0
            }
            finally { $env:LOTROMUSIC_KEYSTROKES = $saved }
        }
    }
}

Describe 'Send-LotroEmote command building' -Tag Offline {
    It 'builds <Expected> from <Emote>' -ForEach @(
        @{ Emote = 'wave';   Expected = '/wave' }
        @{ Emote = '/Dance'; Expected = '/dance' }
    ) {
        InModuleScope LotroMusic -Parameters @{ Emote = $Emote; Expected = $Expected } {
            $script:sent = $null
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { $script:sent = $Command; [pscustomobject]@{ SentAt = Get-Date } }
            Mock Get-LotroConfig {
                [pscustomobject]@{ delivery = [pscustomobject]@{ keystrokes = [pscustomobject]@{
                    textMode = 'ScanCode'; allowList = @('/wave', '/dance', '/emote') } } }
            }
            $r = Send-LotroEmote $Emote
            $script:sent | Should -Be $Expected
            $r.Verified | Should -BeNullOrEmpty
        }
    }

    It 'appends a nonce to /emote text when verifying by chat log' {
        InModuleScope LotroMusic {
            $script:sent = $null
            Mock Find-LotroWindow { [pscustomobject]@{ Handle = [IntPtr]1; ProcessId = 1 } }
            Mock Invoke-ChatCommand { $script:sent = $Command; [pscustomobject]@{ SentAt = Get-Date } }
            Mock Get-ChatLogMark { [pscustomobject]@{ Offsets = @{ x = 0 }; Time = Get-Date } }
            Mock Get-ChatLogFile { 'x' }
            Mock Watch-ChatLog { [pscustomobject]@{ Line = "Tunesmith tunes up ($Pattern)"; LatencyMs = 420 } }
            Mock Get-LotroConfig {
                [pscustomobject]@{ delivery = [pscustomobject]@{ keystrokes = [pscustomobject]@{
                    textMode = 'ScanCode'; allowList = @('/emote') } } }
            }
            $r = Send-LotroEmote -Text 'tunes up' -Verify ChatLog
            $script:sent | Should -Match '^/emote tunes up \(e2e-[0-9a-f]{6}\)$'
            $r.Verified | Should -BeTrue
            $r.LatencyMs | Should -Be 420
            $script:sent | Should -BeLike "*($($r.Nonce))"
        }
    }

    It 'sends nothing with -WhatIf' {
        InModuleScope LotroMusic {
            Mock Invoke-ChatCommand { throw 'should not send' }
            Mock Find-LotroWindow { throw 'should not look for the window' }
            { Send-LotroEmote wave -WhatIf } | Should -Not -Throw
            Should -Invoke Invoke-ChatCommand -Times 0
        }
    }

    It 'rejects emote names that are not plain words' {
        { Send-LotroEmote 'wave; /quit' -WhatIf } | Should -Throw '*letters, digits, and underscores*'
    }
}
