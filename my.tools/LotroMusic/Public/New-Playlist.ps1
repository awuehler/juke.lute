<#
.SYNOPSIS
    Create a named playlist stored as JSON.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function New-Playlist {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name,
        [ValidateSet('Ordered', 'Shuffle')][string]$Order = 'Ordered'
    )

    throw [System.NotImplementedException]::new('New-Playlist: planned for build step 3.')
}
