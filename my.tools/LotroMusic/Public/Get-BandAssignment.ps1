<#
.SYNOPSIS
    Match each part's instrument to band members and prepare their /play sync lines.

.NOTES
    STATUS: stub, implemented in build step 6 (see my.tools\notes_control.md).
#>
function Get-BandAssignment {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][psobject]$Song,
        [Parameter(Mandatory)][hashtable]$Members
    )

    throw [System.NotImplementedException]::new('Get-BandAssignment: planned for build step 6.')
}
