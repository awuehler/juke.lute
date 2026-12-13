<#
.SYNOPSIS
    Read the MusicBridge plugin status file (equipped item, backpack instruments, chat events).

.NOTES
    STATUS: stub, implemented in build step 5 (see my.tools\notes_control.md).
#>
function Read-BridgeStatus {
    [CmdletBinding()]
    param (
        [string]$Character
    )

    throw [System.NotImplementedException]::new('Read-BridgeStatus: planned for build step 5.')
}
