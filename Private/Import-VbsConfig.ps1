function Import-VbsConfig {
    <#
    .SYNOPSIS
        Reads the configuration file and checks that nothing is missing.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $config = Import-PowerShellDataFile -LiteralPath $Path -ErrorAction Stop

    foreach ($key in 'Domain', 'Servers', 'ScanSources', 'OutputPath', 'LogPath') {
        if (-not $config[$key]) { throw "The setting '$key' is missing or empty in $Path." }
    }
    $config
}
