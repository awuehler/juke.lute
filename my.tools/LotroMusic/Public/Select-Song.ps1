<#
.SYNOPSIS
    Pick one or more songs interactively (grid view if available, else numbered prompt).

.NOTES
    STATUS: stub, implemented in build step 2 (see my.tools\notes_control.md).
#>
function Select-Song {
    [CmdletBinding()]
    param (
        [Parameter(ValueFromPipeline)][psobject[]]$InputObject,
        [switch]$Multiple
    )

    throw [System.NotImplementedException]::new('Select-Song: planned for build step 2.')
}
