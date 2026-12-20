<#
.SYNOPSIS
    Search the library index by title, composer, folder, instrument, family, or length.

.NOTES
    STATUS: stub, implemented in build step 2 (see my.tools\notes_control.md).
#>
function Find-Song {
    [CmdletBinding()]
    param (
        [string]$Title,
        [string]$Composer,
        [string]$Folder,
        [string]$Instrument,
        [string]$Family,
        [timespan]$MinLength,
        [timespan]$MaxLength
    )

    throw [System.NotImplementedException]::new('Find-Song: planned for build step 2.')
}
