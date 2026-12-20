<#
.SYNOPSIS
    Scan the Music folder and refresh the cached library index (files and parts).

.NOTES
    STATUS: stub, implemented in build step 2 (see my.tools\notes_control.md).
#>
function Update-AbcLibrary {
    [CmdletBinding()]
    param (
        [string]$MusicPath,
        [string]$CachePath,
        [switch]$Full
    )

    throw [System.NotImplementedException]::new('Update-AbcLibrary: planned for build step 2.')
}
