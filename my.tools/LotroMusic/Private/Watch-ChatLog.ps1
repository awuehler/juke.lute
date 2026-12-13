<#
.SYNOPSIS
    Tail the chat log file and wait for a line matching a pattern (e.g. an e2e nonce).

.NOTES
    STATUS: stub, implemented in build step 1 (see my.tools\notes_control.md).
#>
function Watch-ChatLog {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Pattern,
        [int]$TimeoutSeconds = 10
    )

    throw [System.NotImplementedException]::new('Watch-ChatLog: planned for build step 1.')
}
