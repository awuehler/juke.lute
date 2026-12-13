<#
.SYNOPSIS
    Map an instrument spelling to its in-game item name and family via instruments.json.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Resolve-InstrumentName {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name
    )

    throw [System.NotImplementedException]::new('Resolve-InstrumentName: planned for build step 3.')
}
