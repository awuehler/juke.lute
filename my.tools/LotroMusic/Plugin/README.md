# MusicBridge (planned, build step 5)

A small LOTRO Lua plugin that pairs with the LotroMusic Powershell module. Nothing is implemented yet.

## Planned Duties

  - Read the queue file the module writes to PluginData (`Turbine.PluginData.Load`, polled every few seconds)
  - Show quickslot buttons the player clicks
    - "Next song" (holds the /play command)
    - "Equip: \<instrument\>" (holds the backpack item)
    - "Re-equip \<previous ranged item\>" at the end of a playlist
  - Write a status file for the module
    - Equipped ranged item, instruments in the backpack, character name
    - Emote and music chat lines (`Turbine.Chat.Received`) with timestamps, for e2e verification

## Limits

  - A plugin cannot equip items or run slash commands on its own; every action is a player click
  - PluginData files must match the format the game expects (use an existing Songbook data file as the reference)

## Install (once built)

Copy this folder's plugin files to `Documents\The Lord of the Rings Online\Plugins\` and load it in game with `/plugins load MusicBridge`.
