<#
.SYNOPSIS
    Runs the regex trial and the tokenizer trial on the same input and shows the results.
.DESCRIPTION
    Part 1: eleven MapNetworkDrive lines through both trials.
      Correct = the expected PowerShell, or correctly marked for review
      Review  = could be converted but was marked for review (safe, a person looks at it)
      WRONG   = wrong PowerShell without a warning (dangerous)
    Part 2: the five sample scripts from lab/samples through the regex trial.
.EXAMPLE
    .\Compare-ConvertTrial.ps1
#>
[CmdletBinding()]
param()

. (Join-Path $PSScriptRoot 'RegexTrial.ps1')
. (Join-Path $PSScriptRoot 'TokenizerTrial.ps1')

function Get-Verdict {
    param([string]$Actual, [string]$Expected)
    if ($Actual -eq $Expected) { 'Correct' } elseif (-not $Actual) { 'Review' } else { 'WRONG' }
}

$cases = (Import-PowerShellDataFile -Path (Join-Path $PSScriptRoot 'mapdrive-cases.psd1')).Cases
Write-Output '--- Part 1: MapNetworkDrive, regex and tokenizer ---'
$cases | ForEach-Object {
    [pscustomobject]@{
        Case      = $_.Name
        Regex     = Get-Verdict -Actual (Convert-VbsLineRegex -Line $_.Vbs) -Expected $_.Expected
        Tokenizer = Get-Verdict -Actual (Convert-VbsLineTokenizer -Line $_.Vbs) -Expected $_.Expected
    }
} | Format-Table -AutoSize

Write-Output '--- Part 2: the five sample scripts, regex ---'
$samples = Join-Path -Path $PSScriptRoot -ChildPath '../../lab/samples'
foreach ($file in Get-ChildItem -Path $samples -Filter '*.vbs') {
    $review = 0
    $output = foreach ($line in Get-Content -Path $file.FullName) {
        $converted = Convert-VbsLineRegex -Line $line
        if ($null -eq $converted) { $review++; "# REVIEW: $line" } else { $converted }
    }
    Write-Output "===== $($file.Name): $review line(s) for review"
    $output
    Write-Output ''
}
