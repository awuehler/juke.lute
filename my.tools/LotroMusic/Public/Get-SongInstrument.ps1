<#
.SYNOPSIS
    Report the instrument(s) a melody wants, per part.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Get-SongInstrument {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline)][psobject]$Song
    )

    throw [System.NotImplementedException]::new('Get-SongInstrument: planned for build step 3.')
}
