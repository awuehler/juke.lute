<#
.SYNOPSIS
    Deliver a /play command by clipboard, plugin queue, or (opt-in) keystrokes.

.NOTES
    STATUS: stub, implemented in build step 3 (see my.tools\notes_control.md).
#>
function Send-PlayCommand {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline)][psobject]$Song,
        [int]$Part,
        [ValidateSet('Clipboard', 'Plugin', 'Keystrokes')][string]$Mode = 'Clipboard',
        [switch]$Sync
    )

    throw [System.NotImplementedException]::new('Send-PlayCommand: planned for build step 3.')
}
