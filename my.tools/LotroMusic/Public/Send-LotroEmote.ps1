<#
.SYNOPSIS
    Send one allow-listed emote (or /emote text) to the LOTRO chat box.

.NOTES
    STATUS: stub, implemented in build step 1 (see my.tools\notes_control.md).
#>
function Send-LotroEmote {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Emote')][string]$Emote,
        [Parameter(Mandatory, ParameterSetName = 'Text')][string]$Text,
        [string]$Nonce,
        [ValidateSet('Unicode', 'Paste')][string]$TextMode = 'Unicode',
        [switch]$Verify,
        [int]$TimeoutSeconds = 10
    )

    throw [System.NotImplementedException]::new('Send-LotroEmote: planned for build step 1.')
}
