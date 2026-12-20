<#
.SYNOPSIS
    Report the instrument(s) a melody was tuned for, per part, and the
    quickslot that equips each one.

.DESCRIPTION
    Reads the %%part-name of each part (X:) in an *.abc file, resolves it
    to an in-game item through instruments.json, and finds the quickslot
    whose item (or label) is that instrument. Quickslot is $null when no
    quickslot equips it; such a part cannot be played by Send-PlayCommand.

.PARAMETER Song
    A path to an *.abc file, or the output of ConvertFrom-AbcHeader.

.EXAMPLE
    Get-SongInstrument "$HOME\Documents\The Lord of the Rings Online\Music\juke.lute\favs\Some_Song(lute).abc"
#>
function Get-SongInstrument {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline)][psobject]$Song
    )

    process {
        $header = Get-SongHeader $Song
        foreach ($p in $header.Parts) {
            $item = if ($p.Instrument) { Resolve-InstrumentName $p.Instrument } else { $null }
            $slot = if ($item) { Find-InstrumentQuickslot -Item $item.Name } else { $null }
            [pscustomobject]@{
                PSTypeName = 'LotroMusic.SongInstrument'
                Song       = $header.MusicPath
                Part       = $p.Number
                Title      = $p.Title
                Instrument = $p.Instrument
                Item       = if ($item) { $item.Name } else { $null }
                Family     = if ($item) { $item.Family } else { $null }
                Quickslot  = $slot
            }
        }
    }
}
