<#
.SYNOPSIS
    Focus the client, open chat, type an allow-listed command, send, restore focus (with guards).

.NOTES
    STATUS: stub, implemented in build step 1 (see my.tools\notes_control.md).
#>
function Invoke-ChatCommand {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Command,
        [ValidateSet('Unicode', 'Paste')][string]$TextMode = 'Unicode'
    )

    throw [System.NotImplementedException]::new('Invoke-ChatCommand: planned for build step 1.')
}
