<#
.SYNOPSIS
    Reorder a playlist queue, e.g. grouping songs by instrument to reduce swaps.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Optimize-Queue {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name,
        [switch]$GroupByInstrument
    )

    throw [System.NotImplementedException]::new('Optimize-Queue: planned for build step 3.')
}
