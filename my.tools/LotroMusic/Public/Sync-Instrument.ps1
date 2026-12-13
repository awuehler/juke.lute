<#
.SYNOPSIS
    Compare a song's instrument to what the character holds and decide play, equip, substitute, or skip.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Sync-Instrument {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][psobject]$Song,
        [string]$Equipped,
        [string]$Character
    )

    throw [System.NotImplementedException]::new('Sync-Instrument: planned for build step 3.')
}
