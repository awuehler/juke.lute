<#
.SYNOPSIS
    A short unique marker for matching a sent command to its chat log line.
#>
function New-E2ENonce {
    'e2e-' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
}
