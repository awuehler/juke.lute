#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
.SYNOPSIS
    End-to-end levels 0-7 against a live, attended LOTRO client.
    Run through Invoke-LotroE2E (which enforces level order), or directly:
        Invoke-Pester .\my.tools\LotroMusic\Tests -Tag Level0, Level1

.NOTES
    STATUS: skeleton. Each level is marked -Skip until its build step lands
    (see my.tools\notes_control.md, "End To End Tests").
    Copy e2e-config.example.json to e2e-config.json (git-ignored) and fill in
    the character and hotbar keys before running levels 4 and up.
#>

BeforeAll {
    $root = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $root 'LotroMusic.psd1') -Force
    $configPath = Join-Path $PSScriptRoot 'e2e-config.json'
    if (-not (Test-Path $configPath)) { $configPath = Join-Path $PSScriptRoot 'e2e-config.example.json' }
    $e2e = Get-Content $configPath -Raw | ConvertFrom-Json
}

Describe 'Level 0 - window' -Tag Level0, E2E {
    It 'finds the client window, focuses it, and restores focus' -Skip {
    }
}

Describe 'Level 1 - single emote round trip' -Tag Level1, E2E {
    It 'a nonce /emote appears in the chat log within the timeout' -Skip {
    }
    It 'records which text mode (Unicode or Paste) the client accepts' -Skip {
    }
}

Describe 'Level 2 - repeated emotes' -Tag Level2, E2E {
    It 'five emotes with unique nonces arrive once each, in order' -Skip {
    }
    It 'reports median and worst latency' -Skip {
    }
}

Describe 'Level 3 - interference guards' -Tag Level3, E2E {
    It 'refuses to send while the player is typing' -Skip {
    }
    It 'aborts with no stray keys when focus leaves the client' -Skip {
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
