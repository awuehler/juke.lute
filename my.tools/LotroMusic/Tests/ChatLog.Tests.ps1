#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    Offline tests for the chat log reader, using temporary log files.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-LotroMusicForTest
}

AfterAll { Remove-LotroMusicAfterTest }

Describe 'Chat echo folding' -Tag Offline {
    It '<Why>' -ForEach @(
        @{ Why = 'folds a same-second echo'; Expect = 1; Lines = @('[12/17 08:20:12 PM] Tunesmith tunes up 3 (e2e-17b008)', '[12/17 08:20:12 PM] Tunesmith tunes up 3 (e2e-17b008)') }
        @{ Why = 'folds an echo that crossed a second'; Expect = 1; Lines = @('[12/17 08:20:16 PM] Tunesmith tunes up 4 (e2e-8bcc15)', '[12/17 08:20:17 PM] Tunesmith tunes up 4 (e2e-8bcc15)') }
        @{ Why = 'keeps a real repeat two seconds later'; Expect = 2; Lines = @('[12/17 08:21:46 PM] You bow.', '[12/17 08:21:48 PM] You bow.') }
        @{ Why = 'keeps different lines'; Expect = 2; Lines = @('[12/17 08:21:46 PM] You bow.', '[12/17 08:21:46 PM] You cheer.') }
        @{ Why = 'folds a doubled continuation line'; Expect = 1; Lines = @('Moving Them Off', 'Moving Them Off') }
    ) {
        InModuleScope LotroMusic -Parameters @{ Lines = $Lines; Expect = $Expect } {
            @(Remove-ChatEcho -Lines $Lines).Count | Should -Be $Expect
        }
    }
}

Describe 'Chat log reading' -Tag Offline {
    BeforeEach {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory $dir | Out-Null
    }

    It 'ignores lines written before the mark' {
        InModuleScope LotroMusic -Parameters @{ Dir = $dir } {
            $log = Join-Path $Dir 'chat.txt'
            [IO.File]::WriteAllText($log, "old (e2e-aaaaaa)`r`n")
            $mark = Get-ChatLogMark -Path $Dir -Filter '*.txt'
            [IO.File]::AppendAllText($log, "Tunesmith waves.`r`n")
            @(Read-ChatLogSince -Mark $mark).Line | Should -Be @('Tunesmith waves.')
            Watch-ChatLog -Pattern 'e2e-aaaaaa' -Mark $mark -TimeoutSeconds 1 -PollMs 100 | Should -BeNullOrEmpty
        }
    }

    It 'finds a nonce in a log file created after the mark' {
        InModuleScope LotroMusic -Parameters @{ Dir = $dir } {
            $mark = Get-ChatLogMark -Path $Dir -Filter '*.txt'
            [IO.File]::WriteAllText((Join-Path $Dir 'new.txt'), "Tunesmith tunes up (e2e-bbbbbb)`r`n")
            $hit = Watch-ChatLog -Pattern 'e2e-bbbbbb' -Mark $mark -TimeoutSeconds 2 -PollMs 100
            $hit.Line | Should -Be 'Tunesmith tunes up (e2e-bbbbbb)'
            $hit.LatencyMs | Should -BeGreaterOrEqual 0
        }
    }

    It 'waits for a line to be finished before matching it' {
        InModuleScope LotroMusic -Parameters @{ Dir = $dir } {
            $log = Join-Path $Dir 'chat.txt'
            [IO.File]::WriteAllText($log, '')
            $mark = Get-ChatLogMark -Path $Dir -Filter '*.txt'
            [IO.File]::AppendAllText($log, 'Tunesmith tunes up (e2e-cc')
            @(Read-ChatLogSince -Mark $mark).Count | Should -Be 0
            [IO.File]::AppendAllText($log, "cccc)`r`n")
            (Watch-ChatLog -Pattern 'e2e-cccccc' -Mark $mark -TimeoutSeconds 1 -PollMs 100).Line |
                Should -Be 'Tunesmith tunes up (e2e-cccccc)'
        }
    }

    It 'reads UTF-16 logs' {
        InModuleScope LotroMusic -Parameters @{ Dir = $dir } {
            $log = Join-Path $Dir 'chat.txt'
            [IO.File]::WriteAllText($log, "start`r`n", [Text.Encoding]::Unicode)
            $mark = Get-ChatLogMark -Path $Dir -Filter '*.txt'
            [IO.File]::AppendAllText($log, "Tunesmith bows (e2e-dddddd)`r`n", [Text.Encoding]::Unicode)
            (Watch-ChatLog -Pattern 'e2e-dddddd' -Mark $mark -TimeoutSeconds 1 -PollMs 100).Line |
                Should -Be 'Tunesmith bows (e2e-dddddd)'
        }
    }

    It 'reads a log another process still holds open for writing' {
        InModuleScope LotroMusic -Parameters @{ Dir = $dir } {
            $log = Join-Path $Dir 'chat.txt'
            $writer = [IO.File]::Open($log, 'Create', 'Write', 'ReadWrite')
            try {
                $mark = Get-ChatLogMark -Path $Dir -Filter '*.txt'
                $bytes = [Text.Encoding]::UTF8.GetBytes("Tunesmith cheers (e2e-eeeeee)`r`n")
                $writer.Write($bytes, 0, $bytes.Length); $writer.Flush()
                (Watch-ChatLog -Pattern 'e2e-eeeeee' -Mark $mark -TimeoutSeconds 1 -PollMs 100).Line |
                    Should -Be 'Tunesmith cheers (e2e-eeeeee)'
            }
            finally { $writer.Dispose() }
        }
    }
}
