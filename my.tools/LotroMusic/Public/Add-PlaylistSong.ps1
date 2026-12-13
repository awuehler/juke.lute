<#
.SYNOPSIS
    Append songs to a playlist.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Add-PlaylistSong {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory, ValueFromPipeline)][psobject[]]$Song
    )

    throw [System.NotImplementedException]::new('Add-PlaylistSong: planned for build step 3.')
}
