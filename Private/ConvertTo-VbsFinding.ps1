function ConvertTo-VbsFinding {
    <#
    .SYNOPSIS
        Builds the object for one place where VBScript is used, so every scan source returns the same properties.
    .DESCRIPTION
        Give the path of the file with -Path, or a command line such as 'cscript.exe //B C:\Scripts\a.vbs' with -Command.
        A path on a server's own disk (C:\Scripts) becomes a network path (\\SRV01\C$\Scripts).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Server,

        [Parameter(Mandatory)]
        [string]$Source,

        [string]$Location,

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Command')]
        [string]$Command
    )

    if ($Command) {
        # The script between quotes (its path can have spaces), or a piece of text without spaces.
        if ($Command -notmatch '"(?<script>[^"]+\.vbs)"|(?<script>[^\s"]+\.vbs)\b') { return }
        $Path = $Matches.script
    }
    if ($Path -match '^(?<drive>[A-Z]):(?<rest>\\.*)$') {
        $Path = "\\$Server\$($Matches.drive)`$$($Matches.rest)"
    }

    [pscustomobject]@{
        Server   = $Server
        Source   = $Source
        Location = $Location
        Path     = $Path
    }
}
