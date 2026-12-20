<#
.SYNOPSIS
    Map an instrument spelling to its in-game item name and family via instruments.json.

.DESCRIPTION
    Matching ignores case, apostrophes, and extra spaces, so "Travellers
    Trusty Fiddle" finds "Traveller's Trusty Fiddle". A "+1" (or +2...)
    variant keeps its suffix in Variant but resolves to the same item, so
    a "Lonely Mountain Fiddle +1" plays songs tuned for the Lonely
    Mountain Fiddle. Returns $null when the name is not known.

.OUTPUTS
    Name (item), Family, Variant (e.g. "+1" or $null), Input.
#>
function Resolve-InstrumentName {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name
    )

    if (-not $script:InstrumentCatalog) {
        $script:InstrumentCatalog = Get-Content (Join-Path $script:ModuleRoot 'instruments.json') -Raw | ConvertFrom-Json
    }
    $variant = $null
    $base = $Name.Trim()
    if ($base -match '^(.*?)\s*(\+\d+)$') { $base = $Matches[1]; $variant = $Matches[2] }
    $key = ConvertTo-InstrumentKey $base
    if (-not $key) { return }

    foreach ($item in $script:InstrumentCatalog.items) {
        $names = @($item.name) + @($item.aliases)
        if ($names | Where-Object { (ConvertTo-InstrumentKey $_) -eq $key }) {
            return [pscustomobject]@{ Name = $item.name; Family = $item.family; Variant = $variant; Input = $Name }
        }
    }
}

function ConvertTo-InstrumentKey {
    param ([AllowEmptyString()][string]$Text)
    (($Text -replace "['\u2019]", '') -replace '\s+', ' ').Trim().ToLowerInvariant()
}
