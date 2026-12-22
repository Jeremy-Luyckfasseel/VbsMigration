#Requires -Modules ActiveDirectory, GroupPolicy
<#
.SYNOPSIS
    Tries several ways to find VBScript in the lab and shows what each one finds.
.DESCRIPTION
    Run on DC01 as a domain admin, after the lab is seeded. Compare the output with lab/expected-findings.csv.
    Without -IncludeSysmon the script only reads.
.PARAMETER MemberServer
    Server with the script folder and the scheduled task.
.PARAMETER ScriptFolder
    Folder to search on the member server.
.PARAMETER IncludeSysmon
    Also tries Sysmon on the member server: downloads it from Microsoft, accepts its license, installs it,
    starts the lab task, reads the log and uninstalls it again.
.EXAMPLE
    .\Compare-DiscoverTrial.ps1 -IncludeSysmon
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Used inside the script blocks in $trials')]
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$MemberServer = 'SRV01',

    [ValidateNotNullOrEmpty()]
    [string]$ScriptFolder = 'C:\Scripts',

    [switch]$IncludeSysmon
)

$ErrorActionPreference = 'Stop'
$domain    = (Get-ADDomain).DNSRoot
# \\domain\SYSVOL\domain is a junction (link). -Recurse does not follow links, so start inside it.
$sysvol    = "\\$domain\SYSVOL\$domain"
$reference = '\.vbs\b|\b[cw]script\.exe'      # a .vbs file name, cscript.exe or wscript.exe

$trials = [ordered]@{
    'Get-ChildItem *.vbs' = {
        Get-ChildItem -Path $sysvol -Filter '*.vbs' -Recurse -File | ForEach-Object { $_.FullName }
        Invoke-Command -ComputerName $MemberServer -ScriptBlock {
            Get-ChildItem -Path $using:ScriptFolder -Filter '*.vbs' -Recurse -File | ForEach-Object { $_.FullName }
        }
    }
    'Select-String (text in files)' = {
        Get-ChildItem -Path $sysvol -Recurse -File | Select-String -Pattern $reference |
            ForEach-Object { "$($_.Path): $($_.Line.Trim())" }
        Invoke-Command -ComputerName $MemberServer -ScriptBlock {
            Get-ChildItem -Path $using:ScriptFolder -Recurse -File | Select-String -Pattern $using:reference |
                ForEach-Object { "$($_.Path): $($_.Line.Trim())" }
        }
    }
    'GroupPolicy module' = {
        foreach ($gpo in Get-GPO -All) {
            [xml]$report = Get-GPOReport -Guid $gpo.Id -ReportType Xml
            # local-name() ignores the XML namespaces that a GPO report is full of.
            $report.SelectNodes("//*[local-name()='Script']/*[local-name()='Command']") |
                Where-Object { $_.InnerText -match $reference } |
                ForEach-Object { "GPO '$($gpo.DisplayName)': $($_.InnerText)" }
        }
    }
    'Get-ScheduledTask' = {
        Invoke-Command -ComputerName $env:COMPUTERNAME, $MemberServer -ScriptBlock {
            Get-ScheduledTask | ForEach-Object {
                $name    = "$env:COMPUTERNAME $($_.TaskPath)$($_.TaskName)"
                $command = ($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join '; '
                if ($command -match $using:reference) { "${name}: $command" }
            }
        }
    }
    'Get-ADUser scriptPath' = {
        Get-ADUser -Filter 'scriptPath -like "*"' -Properties scriptPath |
            Where-Object { $_.scriptPath -match $reference } |
            ForEach-Object { "User $($_.SamAccountName): $($_.scriptPath)" }
    }
}

if ($IncludeSysmon) {
    $trials['Sysmon log'] = {
        Invoke-Command -ComputerName $MemberServer -ScriptBlock {
            $folder = Join-Path -Path $env:TEMP -ChildPath 'SysmonTrial'
            $null = New-Item -ItemType Directory -Path $folder -Force
            Invoke-WebRequest -Uri 'https://download.sysinternals.com/files/Sysmon.zip' -OutFile "$folder\Sysmon.zip" -UseBasicParsing
            Expand-Archive -Path "$folder\Sysmon.zip" -DestinationPath $folder -Force

            # Event 1 = a process starts (has the command line), event 7 = a program loads a DLL.
            Set-Content -Path "$folder\config.xml" -Value @'
<Sysmon schemaversion="4.50">
  <EventFiltering>
    <ProcessCreate onmatch="include"><Image condition="end with">script.exe</Image></ProcessCreate>
    <ImageLoad onmatch="include"><ImageLoaded condition="end with">vbscript.dll</ImageLoaded></ImageLoad>
  </EventFiltering>
</Sysmon>
'@
            $since = Get-Date
            Start-Process -FilePath "$folder\Sysmon64.exe" -ArgumentList '-accepteula', '-i', "$folder\config.xml" -Wait -WindowStyle Hidden
            try {
                Start-ScheduledTask -TaskPath '\Lab\' -TaskName 'Legacy Cleanup'
                Start-Sleep -Seconds 10
                Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Sysmon/Operational'; Id = 1, 7; StartTime = $since } |
                    ForEach-Object {
                        $line = $_.Message -split "`r?`n" | Where-Object { $_ -match '^(CommandLine|ImageLoaded):' }
                        "event $($_.Id) $line"
                    }
            }
            finally {
                Start-Process -FilePath "$folder\Sysmon64.exe" -ArgumentList '-u' -Wait -WindowStyle Hidden
                # The uninstall leaves the copy that Sysmon made of itself.
                Remove-Item -Path "$env:windir\Sysmon64.exe" -Force -ErrorAction SilentlyContinue
                Remove-Item -Path $folder -Recurse -Force
            }
        }
    }
}

foreach ($name in $trials.Keys) {
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $found = @(& $trials[$name])
        Write-Output "--- ${name}: $($found.Count) found in $([math]::Round($watch.Elapsed.TotalSeconds, 1)) s"
        $found | ForEach-Object { "    $_" }
    }
    catch {
        Write-Output "--- ${name}: FAILED: $_"
    }
}
