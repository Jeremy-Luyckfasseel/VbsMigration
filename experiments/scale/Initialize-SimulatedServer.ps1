<#
.SYNOPSIS
    Gives this computer many extra names, so it can stand in for many servers. Only for a GitHub Actions computer.
.DESCRIPTION
    Every name (SIM001, SIM002, ...) points to this computer in the hosts file. PowerShell Remoting and the
    share C$ then work for each name, with a connection of its own. The names DEAD01, DEAD02, ... point to an
    address where nothing answers, like servers that are switched off.
    It lowers security settings, so it refuses to run on a computer that isn't thrown away afterwards.
.PARAMETER Count
    Number of simulated servers.
.PARAMETER DeadCount
    Number of servers that don't answer.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 999)]
    [int]$Count = 100,

    [ValidateRange(0, 99)]
    [int]$DeadCount = 10
)

$ErrorActionPreference = 'Stop'
if (-not $env:GITHUB_ACTIONS) { throw 'This script lowers security settings. Run it only on GitHub Actions.' }

# 192.0.2.x is reserved for documentation (RFC 5737), so no computer ever answers there.
$names  = 1..$Count | ForEach-Object { '127.0.0.1 SIM{0:000}' -f $_ }
if ($DeadCount) { $names += 1..$DeadCount | ForEach-Object { '192.0.2.{0} DEAD{0:00}' -f $_ } }
Add-Content -LiteralPath "$env:SystemRoot\System32\drivers\etc\hosts" -Value $names

# Windows normally refuses to log on to itself under another name.
$lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
$smb = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
$null = New-ItemProperty -Path $lsa -Name DisableLoopbackCheck      -Value 1 -PropertyType DWord -Force
$null = New-ItemProperty -Path $smb -Name DisableStrictNameChecking -Value 1 -PropertyType DWord -Force
Restart-Service -Name LanmanServer -Force

$null = Enable-PSRemoting -Force -SkipNetworkProfileCheck
Set-Item -Path WSMan:\localhost\Client\TrustedHosts -Value 'SIM*,DEAD*' -Force
# One computer now gets the connections of all servers together, so it needs higher limits than a real server.
Set-Item -Path WSMan:\localhost\Shell\MaxShellsPerUser -Value 1000 -Force -WarningAction SilentlyContinue
Set-Item -Path WSMan:\localhost\Shell\MaxConcurrentUsers -Value 100 -Force -WarningAction SilentlyContinue
Restart-Service -Name WinRM -Force
