<#
.SYNOPSIS
    Shared test setup: import a fresh copy of the module, remove it after.
#>
function Import-LotroMusicForTest {
    $manifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'LotroMusic.psd1'
    Import-Module $manifest -Force -Global
}

function Remove-LotroMusicAfterTest {
    Remove-Module LotroMusic -ErrorAction SilentlyContinue
}
