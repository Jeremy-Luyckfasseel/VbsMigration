<#
.SYNOPSIS
    Runs the module in the lab and compares the result with expected-findings.csv.
.DESCRIPTION
    Run on DC01 as a domain admin, after the lab is seeded. It searches, converts and writes a report, and then shows
    for each line of the answer key whether it was found with the right status. It also checks with a hash
    that the original scripts didn't change.
.PARAMETER ConfigPath
    Configuration file. The example configuration is made for this lab.
.EXAMPLE
    .\Test-VbsLab.ps1
#>
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\Config\VbsMigration.config.example.psd1')
)

Import-Module -Name (Join-Path $PSScriptRoot '..\VbsMigration.psd1') -Force
$output = (Import-PowerShellDataFile -LiteralPath $ConfigPath).OutputPath

$found     = @(Find-VbsUsage -ConfigPath $ConfigPath)
$originals = $found.Path | Sort-Object -Unique | Where-Object { Test-Path -LiteralPath $_ }
$before    = $originals | ForEach-Object { (Get-FileHash -LiteralPath $_).Hash }

$results = @($found | Convert-VbsScript -OutputPath $output -Force)
$null    = $results | New-VbsMigrationReport -OutputPath $output
$results | Format-Table -Property Server, Source, Status, Path -AutoSize | Out-String -Width 220

Import-Csv -LiteralPath (Join-Path $PSScriptRoot 'expected-findings.csv') | ForEach-Object {
    $expected = $_
    $match = $results | Where-Object {
        $_.Server -eq $expected.Server -and $_.Source -eq $expected.Source -and (Split-Path -Path $_.Path -Leaf) -eq $expected.Script
    }
    [pscustomobject]@{
        Source   = $expected.Source
        Script   = $expected.Script
        Expected = $expected.ExpectedStatus
        Actual   = if ($match) { $match.Status -join ', ' } else { 'NOT FOUND' }
        Correct  = $match.Status -eq $expected.ExpectedStatus
    }
} | Format-Table -AutoSize | Out-String -Width 220

$after = $originals | ForEach-Object { (Get-FileHash -LiteralPath $_).Hash }
"Original scripts unchanged: $(($before -join ' ') -eq ($after -join ' ')) ($(@($originals).Count) files)"
