#Requires -Modules ActiveDirectory, GroupPolicy
<#
.SYNOPSIS
    Places sample VBScripts at known locations in the lab, so discovery can be verified.

.DESCRIPTION
    Run on DC01 as a domain admin. The script is safe to run more than once.
    It creates:
      DC01  - GPO 'Legacy Drive Mappings', linked to the domain, with logon script MapDrives.vbs
      DC01  - NETLOGON\NetlogonLogon.vbs, set as the logon script of user 'labuser1'
      SRV01 - C:\Scripts\Legacy with CleanupTemp.vbs, CopyDefaults.vbs, Inventory.vbs, run-legacy.cmd
      SRV01 - scheduled task '\Lab\Legacy Cleanup' that runs CleanupTemp.vbs
      SRV01 - shares 'Home' and 'Shared' that the logon scripts map
    lab\expected-findings.csv lists what the tool must find.

.PARAMETER MemberServer
    Name of the member server that gets the script folder and scheduled task.

.PARAMETER UserPassword
    Password for the test user 'labuser1'. Must meet the domain password policy.

.EXAMPLE
    .\Initialize-VbsLab.ps1 -UserPassword (Read-Host -AsSecureString 'Password for labuser1')
#>
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$MemberServer = 'SRV01',

    [Parameter(Mandatory)]
    [securestring]$UserPassword
)

$ErrorActionPreference = 'Stop'

$samples  = Join-Path -Path $PSScriptRoot -ChildPath 'samples'
$domain   = Get-ADDomain
$policies = "\\$($domain.DNSRoot)\SYSVOL\$($domain.DNSRoot)\Policies"
$netlogon = "\\$($domain.DNSRoot)\NETLOGON"

# --- 1. GPO with a logon script (DC01) --------------------------------------
Write-Output '[1/3] GPO logon script'
$gpoName = 'Legacy Drive Mappings'
$gpo = Get-GPO -Name $gpoName -ErrorAction SilentlyContinue
if (-not $gpo) {
    $gpo = New-GPO -Name $gpoName
    $null = New-GPLink -Guid $gpo.Id -Target $domain.DistinguishedName
}

$gpoFolder  = Join-Path -Path $policies -ChildPath "{$($gpo.Id)}"
$scriptsDir = Join-Path -Path $gpoFolder -ChildPath 'User\Scripts'
$logonDir   = Join-Path -Path $scriptsDir -ChildPath 'Logon'
$null = New-Item -ItemType Directory -Path $logonDir -Force
Copy-Item -Path (Join-Path $samples 'MapDrives.vbs') -Destination $logonDir -Force

# scripts.ini tells Windows which logon scripts this GPO runs. It must be UTF-16 ("Unicode").
$ini = "`r`n[Logon]`r`n0CmdLine=MapDrives.vbs`r`n0Parameters=`r`n"
Set-Content -Path (Join-Path $scriptsDir 'scripts.ini') -Value $ini -Encoding Unicode

# Tell clients the GPO now has user scripts, and raise the user version so they apply it.
# The user version is stored in the upper 16 bits, so user version 1 = 65536.
$gpoDn = "CN={$($gpo.Id)},CN=Policies,CN=System,$($domain.DistinguishedName)"
Set-ADObject -Identity $gpoDn -Replace @{
    gPCUserExtensionNames = '[{42B5FAAE-6536-11D2-AE5A-0000F87571E3}{40B66650-4972-11D1-A7CA-0000F87571E3}]'
    versionNumber         = 65536
}
Set-Content -Path (Join-Path $gpoFolder 'GPT.INI') -Value "[General]`r`nVersion=65536" -Encoding Ascii

# --- 2. Old-style logon script on a user account (DC01) ---------------------
Write-Output '[2/3] NETLOGON logon script for labuser1'
Copy-Item -Path (Join-Path $samples 'NetlogonLogon.vbs') -Destination $netlogon -Force

$userName = 'labuser1'
if (-not (Get-ADUser -Filter "SamAccountName -eq '$userName'")) {
    New-ADUser -Name $userName -SamAccountName $userName -AccountPassword $UserPassword -Enabled $true
}
Set-ADUser -Identity $userName -ScriptPath 'NetlogonLogon.vbs'

# --- 3. Script folder, shares and scheduled task (SRV01) --------------------
Write-Output "[3/3] Script folder, shares and scheduled task on $MemberServer"
$session = New-PSSession -ComputerName $MemberServer
try {
    Invoke-Command -Session $session -ScriptBlock {
        $ErrorActionPreference = 'Stop'
        $folders = 'C:\Scripts\Legacy\Archive', 'C:\Scripts\Defaults', 'C:\Shares\Home\labuser1', 'C:\Shares\Shared\Projects'
        $null = New-Item -ItemType Directory -Path $folders -Force
        Set-Content -Path 'C:\Scripts\Legacy\app.log' -Value 'sample log line'
        Set-Content -Path 'C:\Scripts\Defaults\app.ini' -Value '[app]'

        # Lab only: everyone gets full access on the shares.
        foreach ($share in 'Home', 'Shared') {
            if (-not (Get-SmbShare -Name $share -ErrorAction SilentlyContinue)) {
                $null = New-SmbShare -Name $share -Path "C:\Shares\$share" -FullAccess 'Everyone'
            }
        }
    }

    foreach ($file in 'CleanupTemp.vbs', 'CopyDefaults.vbs', 'Inventory.vbs', 'run-legacy.cmd') {
        Copy-Item -Path (Join-Path $samples $file) -Destination 'C:\Scripts\Legacy' -ToSession $session -Force
    }

    Invoke-Command -Session $session -ScriptBlock {
        $action  = New-ScheduledTaskAction -Execute 'cscript.exe' -Argument '//B //NoLogo C:\Scripts\Legacy\CleanupTemp.vbs'
        $trigger = New-ScheduledTaskTrigger -Daily -At '02:00'
        $null = Register-ScheduledTask -TaskName 'Legacy Cleanup' -TaskPath '\Lab\' -Action $action `
            -Trigger $trigger -User 'SYSTEM' -RunLevel Highest -Force
    }
}
finally {
    Remove-PSSession -Session $session
}

Write-Output 'Done. The tool should find:'
Import-Csv -Path (Join-Path $PSScriptRoot 'expected-findings.csv') | Format-Table -AutoSize
