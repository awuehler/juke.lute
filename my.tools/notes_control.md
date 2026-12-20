# Table Of Contents

- [Table Of Contents](#table-of-contents)
  - [Music Control (In Development)](#music-control-in-development)
  - [Quick Start (Step 1)](#quick-start-step-1)
  - [Ground Rules](#ground-rules)
  - [Architecture](#architecture)
  - [1. Library Index](#1-library-index)
  - [2. Selection And Queue](#2-selection-and-queue)
  - [3. Instrument Check](#3-instrument-check)
  - [4. Delivery](#4-delivery)
  - [5. Emote Injection](#5-emote-injection)
  - [6. Watching Playback](#6-watching-playback)
  - [7. Session Log](#7-session-log)
  - [8. Band Play](#8-band-play)
  - [End To End Tests](#end-to-end-tests)
  - [Module Layout](#module-layout)
  - [Build Order](#build-order)
  - [Open Questions](#open-questions)

## Music Control (In Development)

A PowerShell module (`my.tools\LotroMusic`) to pick, queue, and hand off *.abc melodies to LOTRO from outside the game client. It builds on the same Music folder used by the "Jukebox Player" and "Songbook Index" scripts.

- Status: **step 1 built and passing in game** (emote injection, emote list, long emotes, music mode; levels 0 to 5 of the e2e suite); instrument equip by quickslot key passing in game (level 6); playing a song on the instrument it was tuned for, and stopping it, passing in game (level 7); every other public function is a stub until its build step lands
- Target: Powershell 7 (Windows Powershell 5.1 also loads it), Pester 5 or newer for tests

## Quick Start (Step 1)

Keystroke sending is off by default. Turn it on for one Powershell session only, then send an emote:

    PS> Import-Module .\my.tools\LotroMusic\LotroMusic.psd1
    PS> Send-LotroEmote wave -WhatIf                 # shows the command, sends nothing
    PS> $env:LOTROMUSIC_KEYSTROKES = '1'
    PS> Send-LotroEmote wave
    PS> Send-LotroEmote -Text 'tunes up' -Verify Manual

To leave it on for good, create `%APPDATA%\LotroMusic\config.json` with your own overrides (it is merged over the module's config.json and never committed):

    { "delivery": { "keystrokes": { "enabled": true } } }

Chat log read-back (`-Verify ChatLog`) needs chat logging on in game. Until its file name and folder are confirmed, every `*.txt` file in the LOTRO home folder is watched; set `chatLogPath` (file or folder) in the same user config once known.

End to end tests (offline tests first, then levels 0 to 3 against the running client; stops at the first failure):

    PS> Invoke-LotroE2E                 # asks you to type GO first
    PS> Invoke-LotroE2E -Level 1        # one level only

  - Level 1 tries all three text modes (ScanCode, Unicode, Paste) and saves the first that works to `Tests\e2e-state.json` for later levels
  - A `Typing` pre-flight runs first: a small scratch window takes focus for a few seconds while text is typed into it
  - Level 3 asks you to tap Shift, then opens a small focus-stealing window mid-send to prove no keys leak; clear the game's chat box when it asks
  - Levels 4 to 7 ask questions at the console, so they only run when asked for: `Invoke-LotroE2E -Level 4,5,6,7`
  - Offline tests only: `Invoke-Pester .\my.tools\LotroMusic\Tests -Tag Offline`

Emotes and music mode (with keystroke sending on):

    PS> Get-LotroEmote dance*                        # names from the in-game list, with scan results
    PS> Get-LotroEmote dance* -Scan                  # try each one in game: Available, Locked, Unknown, Busy
    PS> Get-LotroEmote | Where-Object Status -eq Available
    PS> Measure-LotroEmote dance                     # press Enter when it ends, L + Enter when it starts over
    PS> Measure-LotroEmote 'dance*' -SaveToModule    # check the dance rules by hand; writes emote-durations.json
    PS> Send-LotroEmote dance_jig -Verify ChatLog -Wait
    PS> Set-LotroMusicMode On                        # instrument must be equipped
    PS> Set-LotroMusicMode Off
    PS> Set-LotroInstrument Lute                     # press the Lute quickslot key, check with /music
    PS> Set-LotroInstrument summer                   # a unique part of the label (full item names, e.g. Summer Celebration Bassoon)
    PS> Set-LotroInstrument Ctrl+=                   # or the key
    PS> Set-LotroInstrument -Unequip                 # press the Bow slot; the bow replaces the instrument
    PS> Get-SongInstrument 'juke.flute\favs\A_Alyabyev-Solovey(flute)'   # the instrument each part was tuned for, and its quickslot
    PS> Send-PlayCommand 'juke.flute\favs\A_Alyabyev-Solovey(flute)' -Mode Keystrokes   # equip, /music, /play, wait for the start line
    PS> Send-PlayCommand 'juke.duet\favs\<song>' -Instrument Flute -Mode Keystrokes     # the duet part for that instrument
    PS> Stop-LotroSong                               # press MusicEndSong (` by default, from lotro.keymap), then /music off

  - Quickslot keys are set once in `%APPDATA%\LotroMusic\config.json` (`quickslots`: key, label, kind `instrument` or `other`); only those keys are ever pressed
  - The game has no equip or unequip command, so a ranged item on its own quickslot (kind `other`) is how an instrument is put away
  - Each quickslot can name the `item` it equips (e.g. `Lute of Ages`); a song plays only on the quickslot whose item matches its `%%part-name` (aliases and +1 variants count, other members of the family do not)
  - Music mode is left first (number keys play notes in it); the check sends `/music` and watches for the no-instrument line, which shows that *an* instrument is equipped, not which one (`-Verify Manual` asks)

## Ground Rules

The LOTRO terms of service forbid 3rd party programs that play the game on behalf of the player. This module is designed so that **the player triggers every in-game action**; the module only prepares the next one.

  - Default delivery is the clipboard (player pastes the command)
  - Keystroke injection is opt-in, for attended use only, one command per action
  - A small allow-list of commands (/play, /playstart, /music, /emote, a few emotes) plus the emote names in emotes.json is all that may be sent
  - Nothing runs unattended (idle input check; no timers that fire commands on their own)

## Architecture

    +----------------- Powershell (outside the game) -----------------+
    | 1. Library index -> 2. Select/queue -> 3. Instrument check      |
    |                                              |                  |
    | 7. Session log <- 6. Watch playback <- 4/5. Deliver (play/emote)|
    +-----------------------------------------------------------------+
                  | clipboard / keystrokes / PluginData files
                  v
       LOTRO client + MusicBridge plugin (equip buttons, next song, status)

## 1. Library Index

`Update-AbcLibrary` scans the Music folder and caches one record per file and per part.

  - Header fields: `X:` (part number), `T:` (title plus "(m:ss)" duration), `C:`, `M:`, `Q:`, `K:`
  - `%%part-name` gives the exact in-game instrument for each part (present in the jukebox files)
  - `/play` path is relative to Music without the `.abc` extension, e.g. `juke.violin\favs\Artist-Song(violin)`
  - Incremental rescan (only files changed since the last index); cache kept as JSON outside the repo

## 2. Selection And Queue

  - `Find-Song` filters by title, composer, folder, instrument, family, and length
  - `Select-Song` offers an interactive pick list (`Out-ConsoleGridView` if installed, else a numbered prompt like jukebox.ps1)
  - `New-Playlist`, `Add-PlaylistSong`, `Get-NextSong` keep playlists and queue state as JSON
  - `Optimize-Queue -GroupByInstrument` reorders a shuffle so fewer instrument swaps are needed

## 3. Instrument Check

`Get-SongInstrument` reports which instrument(s) a melody wants; `Sync-Instrument` compares that to what the character holds.

  - `instruments.json` maps spelling variants seen in the files to in-game item names (e.g. "Travellers Trusty Fiddle" -> "Traveller's Trusty Fiddle") and to a family (lute, fiddle, flute, bassoon, harp, ...)
  - Fallback order when `%%part-name` is missing: filename suffix "(bassoon)", then folder name "juke.bassoon"
  - Exact item match passes; same family is a warning (fiddles do not sound alike); no match blocks the send

| Situation | Action |
|---|---|
| Right instrument equipped | Send the /play command |
| Right instrument on a quickslot | Press its key (`Set-LotroInstrument`) |
| Not carried by this character | Skip, offer a family substitute, or name a character that has it |
| Multi-part file | Pick the part that matches the equipped instrument (`/play <file> <part>`) |
| End of playlist | Press the ranged item's quickslot (`Set-LotroInstrument -Unequip`) |

Plugins cannot equip items and LOTRO has no /equip command; equipping is always a player click on a quickslot (or, in opt-in keystroke mode, a hotbar key the player assigned).

## 4. Delivery

`Send-PlayCommand -Mode Clipboard|Plugin|Keystrokes`

| Mode | How | Notes |
|---|---|---|
| Clipboard (default) | `/play <path>` placed on the clipboard | Player pastes into chat |
| Plugin | Queue written to PluginData; MusicBridge shows a "Next song" quickslot | Same mechanism Songbook uses |
| Keystrokes | `Invoke-ChatCommand` (shared with emotes) | Opt-in; attended only |

Every send first runs the instrument check.

## 5. Emote Injection

`Send-LotroEmote dance` or `Send-LotroEmote -Text "tunes up"` is the simplest possible end-to-end path, so it is built and proven first. `/play` keystroke delivery reuses the same plumbing.

  - `Find-LotroWindow`: locate the lotroclient64 main window (pick by character if more than one)
  - `Invoke-ChatCommand`: bring the window forward, Enter, type, Enter, restore focus
    - SendInput with scan codes (DirectX clients often ignore virtual-key only input)
    - Text modes: ScanCode (default; LOTRO reads DirectInput scan codes), Unicode, or Paste (clipboard + Ctrl+V, clipboard restored); level 1 decides which the client accepts
    - A client restored from minimized gets a longer settle delay first, since any letter that lands before the chat box opens is a game keybind
  - Guards
    - Check the foreground window before every key; abort if focus moved
    - Refuse to send while the player is typing (any key held in the last 2 seconds); moving the mouse does not count, but any input, mouse included, keeps the idle stop away
    - Allow-list of commands (plus the emote names in emotes.json) only; at least 2 seconds between sends; nothing after 10 minutes idle
    - If LOTRO runs elevated, the script must run elevated too (UIPI)

Verification sources (proof the game received the command):

| Source | How | Notes |
|---|---|---|
| Chat log file | Enable logging on a chat tab that shows emotes; `Watch-ChatLog` tails it | No plugin needed |
| Plugin listener | MusicBridge listens to chat and writes emote lines to its status file | Exact timestamps |
| Screenshot | Before/after capture of the client window | Failure diagnosis only |

Each test `/emote` carries a nonce, e.g. `/emote tunes up (e2e-7f3a)`, and passes only when that exact text shows up within the timeout.

## 6. Watching Playback

`Watch-LotroPlayback`

  - Start: chat log line, plugin status, or the *.abc last-access time (blind to replays within about an hour)
  - End: start time plus the "(m:ss)" duration from the title
  - Also checks that the equipped instrument matched the part that was played

## 7. Session Log

`Export-SessionLog` writes timestamp, title, composer, folder, instrument, part, and length to CSV (and optional "now playing" text for an overlay).

## 8. Band Play

`Get-BandAssignment` matches each part's instrument to the band member who carries it and prepares each member's `/play <file> sync <part>` line, plus `/playstart` for the leader.

## End To End Tests

`Invoke-LotroE2E` runs the Pester suite under `LotroMusic\Tests`. Each level drives the next feature through the same path; a failure stops the run.

| Level | Test | Proves |
|---|---|---|
| 0 Window | Find, focus, restore | Window handling |
| 1 Emote | One nonce /emote round trip per text mode | Keys arrive and can be read back; picks the text mode |
| 2 Repeat | Five emotes, unique nonces | Pacing, no drops or doubles, latency numbers |
| 3 Interference | Send while typing / chat box open | Guards hold, no stray keys |
| 4 Emotes | Scan a sample (wave, bow, jump, dance); send a locked one; time the long emote (the test stops waiting after `longEmoteMaxSeconds`, default 60, since capped dances run 200 or 400 s); send a second emote mid-dance | Replies are classified; a locked emote is not reported as delivered; play time and interrupt behavior recorded |
| 5 Music mode | `/music off`, `/music`, `/music off`, with the player confirming each | Enter and leave music mode; never left on after a failure |
| 6 Instrument | Bow quickslot, then each instrument's quickslot with the bow between, each checked with `/music`; the player confirms one; the same key pressed twice is recorded | Unequip and equip by quickslot key |
| 7 Play | A harp song is refused; the 10 s lute fixture plays to its end (finds whether /play takes \ or /); one favs song per instrument quickslot plays 15 s and is stopped with the MusicEndSong key (checked by the "You stop playing your song." line); several random solo songs from the library (not juke.duet; e2e-config randomSongCount, default 3, needing at least randomSongMinInstruments, default 2, different instruments) are each checked against their quickslot, equipped, announced in chat before /play and after the start (Send-PlayCommand -Announce, config play.announce), and the chat log order is checked; the duet fixture's flute part; the note keys from lotro.keymap are shown and the player plays several (Wait-NoteKeyPress reads key state only) | Song paired with its instrument, start detection, interrupt |
| 8 Queue | 3 song playlist across 2 instruments | Queue + instrument check + log together |
| 9 Recovery | Alt-tab mid-test, client closed | Clean abort and clear error |

  - Fixtures live in `LotroMusic\Tests\Fixtures\_e2e` and are copied into `Music\_e2e` by the test setup
  - Run tests in a quiet spot in game; /emote text is visible to nearby players
  - Without a live client: the offline tests (mocked guards, chat log reader, module shape) and the `Typing` pre-flight, which types into a scratch window this test opens, in all three text modes, to prove the real key path; levels 0 and up need the client
  - The nonce match proves the text reached a chat log line, not which channel it went to; watch the first runs by eye (a lost leading `/` would say the text aloud instead of emoting)

## Module Layout

    my.tools\LotroMusic\
      LotroMusic.psd1 / LotroMusic.psm1
      config.json           default paths and delivery mode (overridable)
      instruments.json      item name variants and families
      emotes.json           in-game emote names, long emotes, dance play rules, chat reply patterns
      emote-durations.json  measured emote play times (shared game data)
      Public\               exported commands (one file each)
      Private\              helpers (abc parsing, window/input, bridge files)
      Plugin\               MusicBridge Lua plugin (step 5)
      Tests\                Pester 5 suites and e2e fixtures

## Build Order

  1. Emote injection with test levels 0 to 3 (window, input, chat log read back); then the emote list, long emotes, and music mode, levels 4 and 5
  2. Library index with parts and instruments, plus search
  3. Playlists, delivery (clipboard and keystrokes), instrument check; test levels 6 and 7
  4. Session log and chat log watching; test level 8
  5. MusicBridge plugin (equip buttons, next song, status); test level 9
  6. Band helpers

## Open Questions

Confirmed in game (2026-12-16, levels 0 to 3 all passing):

  - Chat log: `Documents\The Lord of the Rings Online\General_<yyyymmdd>_<n>.txt`, plain text with no BOM, a new file each session, lines like `[12/16 07:14:40 PM] <Character> tunes up (e2e-f40768)`
  - The game can write one event twice (same timestamp, same text) when two filters on the logged tab both carry emotes; hand-typed emotes double too. Readers fold identical back-to-back lines
  - All three text modes work: ScanCode (the default), Unicode, and Paste
  - Read-back latency: about 3 to 4.5 seconds from send to chat log line
  - Idle time must use the `GetTickCount` clock that `GetLastInputInfo` uses. On PowerShell 7, `Environment.TickCount` stops while the PC sleeps, and after a sleep the typing and idle guards were wrong by the whole time asleep (level 3 caught this)

  - Emote replies in the chat log: `You wave to everyone.` (works), `You are not able to use the jump emote... yet...` (locked), `Unknown Command`, `You are too busy to do that right now.`; a locked reply also starts with "You", so refusals are checked first
  - There is no slash command that lists emotes; the list is the Collections > Emotes panel, copied into `LotroMusic\emotes.json` (names use letters, digits, and underscores, e.g. `dance_elf2`)
  - Without an instrument equipped, `/music` writes `You can't play music without an equipped instrument.`; no other music mode line was seen in the log
  - A song start is logged as `You begin playing "<Title> (m:ss)."` (useful for watching playback, step 4)
  - Levels 4 and 5 (2026-12-17): `/dance` loops until something else happens (see the dance rules below); `/wave` in the middle of it plays and cuts the dance short (no busy reply); `/jump` is locked on the test character; `/music` and `/music off` enter and leave music mode and write no chat line, so only the player can confirm them
  - `/music` toggles (a second `/music` leaves music mode), so `Set-LotroMusicMode On` sends `/music off` first; `/music` does not equip an instrument from the bags
  - How the dances play (player's notes, 2026-12-18; kept as `playRules` in `emotes.json`):
    - `/dance`: 1 to 2 s cycle, loops until interrupted
    - `/dance1` to `/dance3`: 2 to 4 s cycle, loops until interrupted
    - `/dance_elf`, `_elf2`, `_dwarf`, `_dwarf2`, `_hobbit`, `_hobbit2`, `_man`, `_man2`: 4 to 8 s cycle, loops, stops by itself after 200 s
    - `/dance_<race>3` and `/dance_<race>4`: 4 to 8 s cycle, loops, stops by itself after 400 s
    - Other `/dance_<name>` (jig, lute, stoor): 4 to 8 s cycle, loops, stops by itself after 200 s
    - Timing runs agree on the stop times (dance_elf4 400.6 s, dance_stoor 198.4 s). Hand-timed cycles read long (dance 13.1 s, dance1 8.5 s), because they include the send delay and reaction time, so the rule's cycle wins
  - Level 6 (2026-12-19): the bow's quickslot replaces the instrument in the ranged slot (`/music` then reports no instrument); every instrument quickslot equips its instrument; pressing the key of the instrument already held leaves it equipped
  - Note keys (game Key Mapping screen, 2026-12-19): 1-8 play C3-C4, Shift+1-8 play C4-C5, Ctrl+1-8 play B2, C#3, D#3, E3, F#3, G#3, A#3, B3. In lotro.keymap the flag bits are 0x1 Shift, 0x2 Ctrl (0x4 Alt, by the same reading of the quickslot rows); config noteKeys.modifierBits
  - An equipped instrument is sometimes not drawn on the character (seen 2026-12-19 after seven swaps in a row) although the character panel shows it; the manual equip check asks about the character panel
  - Level 7 (2026-12-19): `/play juke.flute\favs\<name>` works with backslashes and no .abc; a single-part file plays without its part number (X: 4, X: 9 included); a duet part plays with `/play <file> <X number>`; the start logs `You begin playing "<T: title>."`; the MusicEndSong key (the backtick key, DIK_GRAVE) stops a song and logs `You stop playing your song.`; a song that ends by itself logs nothing
  - Item swaps have a cooldown (anti-exploit, longest on weapons): pressing the bow again about 8 s after the last bow press wrote `Cooldown timer not expired.` and did nothing. `Set-LotroInstrument` presses again after `quickslotCooldown.retrySeconds` (10) when that line appears, and a quickslot's `cooldownSeconds` (bow: 20) keeps it from being pressed sooner

Still to confirm in game before building on them:

  - Whether Enter is safe to send while another game panel (e.g. the map) has focus
  - Whether instrument swaps are blocked in combat or during a song
  - Whether Ctrl+6, Ctrl+7, Ctrl+8 play G#3, A#3, B3 in music mode or press the quickslots on the same keys (Set-LotroInstrument always leaves music mode before pressing a quickslot)
  - Whether a custom /emote typed during a song leaves the song playing (level 7 checks for the stop line after the announcement)
