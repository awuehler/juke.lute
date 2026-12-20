<#
.SYNOPSIS
    Write the session's played songs to CSV (and optional now-playing text).

.NOTES
    STATUS: stub, implemented in build step 4 (see my.tools\notes_control.md).
#>
function Export-SessionLog {
    [CmdletBinding()]
    param (
        [string]$Path,
        [switch]$NowPlaying
    )

    throw [System.NotImplementedException]::new('Export-SessionLog: planned for build step 4.')
}
