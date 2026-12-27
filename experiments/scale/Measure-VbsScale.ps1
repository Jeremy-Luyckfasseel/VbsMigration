<#
.SYNOPSIS
    Measures how long the module needs for many scripts and many servers, and checks every result.
.DESCRIPTION
    Without -ServerCount it only uses folders on this computer. With -ServerCount it also searches the simulated
    servers of Initialize-SimulatedServer.ps1, and does the whole run with Invoke-VbsMigration on the largest number.
    Returns one row per test. Find, Convert, Report and Total are seconds. Correct is True when every script was
    found and got the status that belongs to its sample.
.PARAMETER ScriptCount
    Numbers of scripts to convert on this computer.
.PARAMETER ServerCount
    Numbers of simulated servers to search.
.PARAMETER ScriptsPerServer
    Number of scripts in C:\Scripts on every simulated server.
.PARAMETER DeadCount
    Number of servers that don't answer, for one extra search.
.PARAMETER ThrottleLimit
    Number of servers that are searched at the same time.
.PARAMETER ModulePath
    Folder of the module, to measure another version of it.
.PARAMETER WorkPath
    Folder for the test files. It is emptied first.
.EXAMPLE
    .\Measure-VbsScale.ps1 -ScriptCount 100, 1000
.EXAMPLE
    .\Measure-VbsScale.ps1 -ServerCount 1, 10, 100 -DeadCount 10
#>
[CmdletBinding()]
param(
    [int[]]$ScriptCount = @(100, 1000),
    [int[]]$ServerCount = @(),
    [int]$ScriptsPerServer = 100,
    [int]$DeadCount = 0,
    [int]$ThrottleLimit = 64,
    [string]$ModulePath = (Join-Path $PSScriptRoot '../..'),
    [string]$WorkPath = (Join-Path ([System.IO.Path]::GetTempPath()) 'VbsScale')
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path $ModulePath 'VbsMigration.psd1') -Force
Remove-Item -Path $WorkPath -Recurse -Force -ErrorAction Ignore
$null       = New-Item -ItemType Directory -Path $WorkPath
$newTestSet = Join-Path $PSScriptRoot 'New-ScaleTestSet.ps1'

# The status that each sample must get, the same as in lab/expected-findings.csv.
$expected = @{
    MapDrives   = 'FullyConverted'; CopyDefaults  = 'FullyConverted'
    CleanupTemp = 'ReviewNeeded';   NetlogonLogon = 'ReviewNeeded';   Inventory = 'NotConvertible'
}

# Runs a script block and returns its output and the time it took.
function Measure-Step([scriptblock]$Step) {
    $watch  = [System.Diagnostics.Stopwatch]::StartNew()
    $output = @(& $Step)
    [pscustomobject]@{ Output = $output; Seconds = [math]::Round($watch.Elapsed.TotalSeconds, 1) }
}

# True when there are $Count different scripts and each one has the expected status (00001-MapDrives.vbs: FullyConverted).
function Test-Result([object[]]$Result, [int]$Count) {
    $wrong = @($Result | Where-Object { $_.Status -ne $expected[($_.Path -replace '^.*-' -replace '\.vbs$')] })
    $wrong.Count -eq 0 -and @($Result.Path | Sort-Object -Unique).Count -eq $Count
}

function ConvertTo-ResultRow([string]$Test, [int]$Servers, [int]$Scripts, $Find, $Convert, $Report, $Total, [bool]$Correct) {
    [pscustomobject]@{
        Test = $Test; Servers = $Servers; Scripts = $Scripts
        Find = $Find; Convert = $Convert; Report = $Report; Total = $Total; Correct = $Correct
    }
}

# 1. Many scripts on this computer, step by step.
foreach ($count in $ScriptCount) {
    $folder = Join-Path $WorkPath "scripts-$count"
    $output = Join-Path $WorkPath "output-$count"
    & $newTestSet -Path $folder -Count $count

    $find    = Measure-Step { Find-VbsUsage -Path $folder }
    $convert = Measure-Step { $find.Output | Convert-VbsScript -OutputPath $output }
    $report  = Measure-Step { $convert.Output | New-VbsMigrationReport -OutputPath $output }
    ConvertTo-ResultRow -Test 'One computer' -Servers 1 -Scripts $count `
        -Find $find.Seconds -Convert $convert.Seconds -Report $report.Seconds `
        -Total ($find.Seconds + $convert.Seconds + $report.Seconds) `
        -Correct (Test-Result -Result $convert.Output -Count $count)
}

if (-not $ServerCount) { return }

# 2. Many servers. They are all this computer, so each one shows the same C:\Scripts.
& $newTestSet -Path 'C:\Scripts' -Count $ScriptsPerServer
$output = Join-Path $WorkPath 'output-servers'

function Write-Config([string[]]$Server) {
    $file = Join-Path $WorkPath 'scale.config.psd1'
    Set-Content -LiteralPath $file -Value @"
@{
    Domain        = 'not.used'
    Servers       = @('$($Server -join "', '")')
    ThrottleLimit = $ThrottleLimit
    ScanSources   = @{ ScheduledTasks = `$true; Folders = @('C:\Scripts') }
    OutputPath    = '$output'
    LogPath       = '$(Join-Path $WorkPath 'logs')'
}
"@
    $file
}

function Measure-Search([string]$Test, [string[]]$Server, [int]$Answering) {
    $config = Write-Config -Server $Server
    # A server that doesn't answer gives an error. That is expected here, so continue.
    $find    = Measure-Step { Find-VbsUsage -ConfigPath $config -ErrorAction SilentlyContinue }
    $scripts = @($find.Output | Where-Object Source -EQ 'Script folder')
    $unique  = @($scripts.Path | Sort-Object -Unique).Count
    ConvertTo-ResultRow -Test $Test -Servers $Server.Count -Scripts $scripts.Count -Find $find.Seconds -Total $find.Seconds `
        -Correct ($unique -eq $Answering * $ScriptsPerServer)
}

foreach ($count in $ServerCount) {
    Measure-Search -Test 'Search servers' -Server (1..$count | ForEach-Object { 'SIM{0:000}' -f $_ }) -Answering $count
}

$most    = ($ServerCount | Measure-Object -Maximum).Maximum
$servers = @(1..$most | ForEach-Object { 'SIM{0:000}' -f $_ })
if ($DeadCount) {
    $dead = @(1..$DeadCount | ForEach-Object { 'DEAD{0:00}' -f $_ })
    Measure-Search -Test "Search servers, $DeadCount switched off" -Server ($dead + $servers) -Answering $most
}

# 3. The whole run with one command, and the hash of every original before and after.
$before = (Get-ChildItem -Path 'C:\Scripts' -File | Get-FileHash).Hash -join ' '
$config = Write-Config -Server $servers
$run    = Measure-Step { Invoke-VbsMigration -ConfigPath $config }
$after  = (Get-ChildItem -Path 'C:\Scripts' -File | Get-FileHash).Hash -join ' '
$rows   = @(Import-Csv -LiteralPath (Join-Path $output 'report.csv') | Where-Object Source -EQ 'Script folder')
ConvertTo-ResultRow -Test 'Whole run (Invoke-VbsMigration)' -Servers $most -Scripts $rows.Count -Total $run.Seconds `
    -Correct ($before -eq $after -and (Test-Result -Result $rows -Count ($most * $ScriptsPerServer)))
