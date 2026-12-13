<#
.SYNOPSIS
    Resolve the LOTRO home, Music, PluginData, and chat log locations (config.json overrides).
#>
function Get-LotroPaths {
    [CmdletBinding()]
    param ()

    $cfg = Get-LotroConfig
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $home_ = if ($cfg.lotroHome) { $cfg.lotroHome } else { Join-Path $docs 'The Lord of the Rings Online' }

    [pscustomobject]@{
        LotroHome      = $home_
        MusicPath      = if ($cfg.musicPath) { $cfg.musicPath } else { Join-Path $home_ 'Music' }
        PluginDataPath = if ($cfg.pluginDataPath) { $cfg.pluginDataPath } else { Join-Path $home_ 'PluginData' }
        ChatLogPath    = if ($cfg.chatLogPath) { $cfg.chatLogPath } else { $home_ }
        ChatLogFilter  = if ($cfg.chatLogFilter) { $cfg.chatLogFilter } else { '*.txt' }
        CachePath      = if ($cfg.cachePath) { $cfg.cachePath } else { Join-Path $env:LOCALAPPDATA 'LotroMusic' }
    }
}
