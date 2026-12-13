<#
.SYNOPSIS
    Run the end-to-end Pester suite up to a given level.

.NOTES
    STATUS: stub, implemented in build step 1 (see my.tools\notes_control.md).
#>
function Invoke-LotroE2E {
    [CmdletBinding()]
    param (
        [ValidateRange(0, 7)][int]$MaxLevel = 3,
        [string]$Character,
        [string]$OutputPath
    )

    throw [System.NotImplementedException]::new('Invoke-LotroE2E: planned for build step 1.')
}
