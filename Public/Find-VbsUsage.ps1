function Find-VbsUsage {
    <#
    .SYNOPSIS
        Finds VBScript files.
    .DESCRIPTION
        Searches folders on this computer, including subfolders, for .vbs files.
    .PARAMETER Path
        One or more folders to search.
    .EXAMPLE
        Find-VbsUsage -Path C:\Scripts
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Path
    )

    foreach ($folder in $Path) {
        if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
            Write-Error "Folder not found: $folder"
            continue
        }

        Get-ChildItem -LiteralPath $folder -Filter '*.vbs' -File -Recurse | ForEach-Object {
            [pscustomobject]@{
                Server = [Environment]::MachineName
                Source = 'Folder'
                Path   = $_.FullName
            }
        }
    }
}
