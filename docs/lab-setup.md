# Test lab setup

The lab has two Hyper-V VMs on a private network with internet access through NAT:

| VM | Role | IP |
|---|---|---|
| DC01 | Domain controller for `lab.local` (AD, DNS, GPO/SYSVOL) | 192.168.50.10 |
| SRV01 | Member server (scheduled tasks, script folders, shares) | 192.168.50.20 |
| Host | Hyper-V laptop, NAT gateway | 192.168.50.1 |

Both VMs use dynamic memory (1-4 GB), so the lab fits on a 16 GB laptop. Expect about 3-4 hours, mostly waiting for installs.

## 1. Prerequisites (host)

- Hyper-V enabled: `Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All` (admin, then reboot).
- The Windows Server 2025 evaluation ISO from the Microsoft Evaluation Center (180 days, free).
- About 80 GB free disk space.

## 2. Network switch with NAT (host, admin PowerShell)

```powershell
New-VMSwitch -Name 'VbsLab' -SwitchType Internal
New-NetIPAddress -IPAddress 192.168.50.1 -PrefixLength 24 -InterfaceAlias 'vEthernet (VbsLab)'
New-NetNat -Name 'VbsLabNat' -InternalIPInterfaceAddressPrefix '192.168.50.0/24'
```

## 3. Create the VMs (host, admin PowerShell)

```powershell
$iso = 'C:\ISO\WindowsServer2025_eval.iso'   # adjust to your download
New-Item -ItemType Directory -Path 'C:\HyperV' -Force | Out-Null

foreach ($name in 'DC01', 'SRV01') {
    New-VM -Name $name -Generation 2 -MemoryStartupBytes 2GB -SwitchName 'VbsLab' `
        -NewVHDPath "C:\HyperV\$name.vhdx" -NewVHDSizeBytes 60GB
    Set-VMMemory -VMName $name -DynamicMemoryEnabled $true -MinimumBytes 1GB -MaximumBytes 4GB
    Set-VMProcessor -VMName $name -Count 2
    Add-VMDvdDrive -VMName $name -Path $iso
    Set-VMFirmware -VMName $name -FirstBootDevice (Get-VMDvdDrive -VMName $name)
}
Start-VM -Name 'DC01', 'SRV01'
```

Connect to each VM in Hyper-V Manager, press a key to boot from the DVD and install **Windows Server 2025 Standard Evaluation (Desktop Experience)**. Set an Administrator password.

## 4. DC01: domain controller (inside DC01, admin PowerShell)

```powershell
Get-NetAdapter                                   # note the adapter name, usually 'Ethernet'
New-NetIPAddress -InterfaceAlias 'Ethernet' -IPAddress 192.168.50.10 -PrefixLength 24 -DefaultGateway 192.168.50.1
Set-DnsClientServerAddress -InterfaceAlias 'Ethernet' -ServerAddresses 127.0.0.1
Rename-Computer -NewName 'DC01' -Restart
```

After the restart:

```powershell
Install-WindowsFeature -Name AD-Domain-Services, GPMC -IncludeManagementTools
Install-ADDSForest -DomainName 'lab.local' -DomainNetbiosName 'LAB' -InstallDns -Force
# asks for a DSRM (recovery) password, then restarts
```

After the restart, log on as `LAB\Administrator` and let DNS forward internet names:

```powershell
Add-DnsServerForwarder -IPAddress 1.1.1.1, 8.8.8.8
```

## 5. SRV01: member server (inside SRV01, admin PowerShell)

```powershell
New-NetIPAddress -InterfaceAlias 'Ethernet' -IPAddress 192.168.50.20 -PrefixLength 24 -DefaultGateway 192.168.50.1
Set-DnsClientServerAddress -InterfaceAlias 'Ethernet' -ServerAddresses 192.168.50.10
Add-Computer -DomainName 'lab.local' -NewName 'SRV01' -Credential 'LAB\Administrator' -Restart
```

Check from DC01 that remoting works: `Invoke-Command -ComputerName SRV01 { hostname }`.

## 6. Checkpoint (host)

```powershell
Checkpoint-VM -Name 'DC01', 'SRV01' -SnapshotName 'Clean domain'
```

You can always go back to this state with `Restore-VMCheckpoint`.

## 7. Place the sample VBScripts (inside DC01, as LAB\Administrator)

```powershell
$zip = "$env:TEMP\VbsMigration.zip"
Invoke-WebRequest -Uri 'https://github.com/Jeremy-Luyckfasseel/VbsMigration/archive/refs/heads/main.zip' -OutFile $zip
Expand-Archive -Path $zip -DestinationPath 'C:\' -Force
Get-ChildItem -Path 'C:\VbsMigration-main' -Recurse | Unblock-File

Set-Location 'C:\VbsMigration-main\lab'
.\Initialize-VbsLab.ps1 -UserPassword (Read-Host -AsSecureString 'Password for labuser1')
```

The script prints the list from `lab/expected-findings.csv`: everything the tool must find later.

## 8. Verify

```powershell
# GPO logon script
Get-GPOReport -Name 'Legacy Drive Mappings' -ReportType Xml | Select-String 'MapDrives.vbs'
# NETLOGON logon script on the user
Get-ADUser -Identity 'labuser1' -Properties ScriptPath | Select-Object Name, ScriptPath
# Scheduled task and script folder on SRV01
Invoke-Command -ComputerName SRV01 {
    Get-ScheduledTask -TaskPath '\Lab\' | Select-Object TaskName, @{ n = 'Action'; e = { $_.Actions.Arguments } }
    Get-ChildItem -Path 'C:\Scripts\Legacy'
}
```

Optional end-to-end check: log on to SRV01 as `LAB\labuser1`. Drives H:, S: and P: should be mapped.
If `cscript.exe` reports that VBScript is not available, enable it: `Add-WindowsCapability -Online -Name 'VBSCRIPT~~~~'`.

Finally take a second checkpoint on the host: `Checkpoint-VM -Name 'DC01', 'SRV01' -SnapshotName 'Seeded lab'`.
