<#
.SYNOPSIS
    Watch chat log, plugin status, and file access to track song start and end.

.NOTES
    STATUS: stub, implemented in build step 4 (see my.tools\notes_control.md).
#>
function Watch-LotroPlayback {
    [CmdletBinding()]
    param (
        [string]$Character,
        [int]$PollSeconds = 5
    )

    throw [System.NotImplementedException]::new('Watch-LotroPlayback: planned for build step 4.')
}
