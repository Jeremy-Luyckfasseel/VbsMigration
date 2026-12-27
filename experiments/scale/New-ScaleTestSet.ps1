<#
.SYNOPSIS
    Makes many different VBScripts from the five lab samples, for the scale test.
.DESCRIPTION
    Every script gets its own number in the comment, the server names and the folders, so no two are the same.
    The name of the sample stays in the file name (00001-MapDrives.vbs). That way the test knows which status
    every script must get.
.PARAMETER Path
    Folder for the scripts. It is created when it doesn't exist.
.PARAMETER Count
    Number of scripts.
.PARAMETER OtherFiles
    Number of empty .txt files to add, because a real server has many files that are not scripts.
.EXAMPLE
    .\New-ScaleTestSet.ps1 -Path C:\Scripts -Count 1000
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test script')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Path,

    [ValidateRange(1, 99999)]
    [int]$Count = 1000,

    [int]$OtherFiles = 0
)

$ErrorActionPreference = 'Stop'
$folder  = (New-Item -ItemType Directory -Path $Path -Force).FullName
$samples = @(Get-ChildItem -Path (Join-Path $PSScriptRoot '../../lab/samples') -Filter '*.vbs' | ForEach-Object {
    [pscustomobject]@{ Name = $_.Name; Text = Get-Content -LiteralPath $_.FullName -Raw }
})

# [System.IO.File] is much faster than Set-Content for thousands of small files.
foreach ($number in 1..$Count) {
    $sample = $samples[$number % $samples.Count]
    $text   = "' Script $number`r`n" + $sample.Text.Replace('SRV01', "SRV$number").Replace('Legacy', "Legacy$number")
    [System.IO.File]::WriteAllText((Join-Path $folder ('{0:00000}-{1}' -f $number, $sample.Name)), $text)
}
for ($number = 1; $number -le $OtherFiles; $number++) {
    [System.IO.File]::WriteAllText((Join-Path $folder "other$number.txt"), '')
}
