@{
    RootModule           = 'LotroMusic.psm1'
    ModuleVersion        = '0.5.0'
    GUID                 = '5b7f0c2e-8a1d-4c3b-9e2f-6d4a1b0c7e93'
    Author               = 'juke.lute'
    Description          = 'Pick, queue, and hand off LOTRO *.abc melodies from outside the game client (staged; see my.tools\notes_control.md).'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FunctionsToExport    = @(
        'Send-LotroEmote'
        'Get-LotroEmote'
        'Measure-LotroEmote'
        'Set-LotroMusicMode'
        'Set-LotroInstrument'
        'Stop-LotroSong'
        'Get-LotroNoteKey'
        'Invoke-LotroE2E'
        'Update-AbcLibrary'
        'Find-Song'
        'Select-Song'
        'New-Playlist'
        'Add-PlaylistSong'
        'Get-NextSong'
        'Optimize-Queue'
        'Get-SongInstrument'
        'Sync-Instrument'
        'Send-PlayCommand'
        'Watch-LotroPlayback'
        'Export-SessionLog'
        'Get-BandAssignment'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Prerelease = 'staged'
        }
    }
}
