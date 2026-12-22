function Find-VbsInSysvol {
    <#
    .SYNOPSIS
        Searches SYSVOL, which contains the files of all GPOs and the NETLOGON share.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Domain,

        # \\domain\SYSVOL\domain is a link to another folder. -Recurse doesn't follow links, so start inside it.
        [string]$SysvolPath = "\\$Domain\SYSVOL\$Domain"
    )

    if (-not (Test-Path -LiteralPath $SysvolPath)) { throw "$SysvolPath can't be reached." }
    $files = Get-ChildItem -LiteralPath $SysvolPath -Recurse -File

    foreach ($file in $files | Where-Object Extension -EQ '.vbs') {
        ConvertTo-VbsFinding -Server $Domain -Source 'SYSVOL' -Location $file.DirectoryName -Path $file.FullName
    }
    # .xml: scheduled tasks and other settings that a GPO rolls out
    foreach ($hit in $files | Where-Object Extension -In '.cmd', '.bat', '.ps1', '.xml' | Select-String -Pattern '\.vbs\b') {
        ConvertTo-VbsFinding -Server $Domain -Source 'Reference in a file' -Location $hit.Line.Trim() -Path $hit.Path
    }
}
