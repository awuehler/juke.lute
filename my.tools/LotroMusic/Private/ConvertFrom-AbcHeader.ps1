<#
.SYNOPSIS
    Parse header fields and per-part %%part-name values from one *.abc file.

.NOTES
    STATUS: stub, implemented in build step 2 (see my.tools\notes_control.md).
#>
function ConvertFrom-AbcHeader {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Path
    )

    throw [System.NotImplementedException]::new('ConvertFrom-AbcHeader: planned for build step 2.')
}
