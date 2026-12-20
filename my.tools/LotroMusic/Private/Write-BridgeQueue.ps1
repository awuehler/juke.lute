<#
.SYNOPSIS
    Write the queue / equip requests for the MusicBridge plugin to pick up.

.NOTES
    STATUS: stub, implemented in build step 5 (see my.tools\notes_control.md).
#>
function Write-BridgeQueue {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][psobject[]]$Queue,
        [string]$Character
    )

    throw [System.NotImplementedException]::new('Write-BridgeQueue: planned for build step 5.')
}
