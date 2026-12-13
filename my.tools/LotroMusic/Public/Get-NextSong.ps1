<#
.SYNOPSIS
    Return the next song in a playlist queue and advance its position.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Get-NextSong {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name,
        [switch]$Peek
    )

    throw [System.NotImplementedException]::new('Get-NextSong: planned for build step 3.')
}
