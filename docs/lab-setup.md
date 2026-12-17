# Test lab setup

The lab has two Hyper-V VMs on a private network with internet access through NAT:

| VM | Role | IP |
|---|---|---|
| DC01 | Domain controller for `lab.local` (AD, DNS, GPO/SYSVOL) | 192.168.50.10 |
| SRV01 | Member server (scheduled tasks, script folders, shares) | 192.168.50.20 |
| Host | Hyper-V laptop, NAT gateway | 192.168.50.1 |

`lab/New-VbsLab.ps1` builds everything with one command. Both VMs use dynamic memory (1-4 GB), so the lab fits on a 16 GB laptop.

## 1. Prerequisites (once)

1. Enable Hyper-V in an elevated PowerShell, then restart:
   ```powershell
   Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
   ```
2. Download the **Windows Server 2025** evaluation ISO (free, 180 days) from the Microsoft Evaluation Center.
3. About 40 GB free disk space.

## 2. Build the lab (about 30-45 minutes)

In an elevated PowerShell on the laptop, from the repository folder:

```powershell
Set-Location .\lab
.\New-VbsLab.ps1 -IsoPath 'C:\path\to\WindowsServer2025.iso' -AdminPassword (Read-Host -AsSecureString 'Lab password')
```

The password is used for `Administrator`/`LAB\Administrator` and the test user `labuser1`. Use at least 8 characters with upper case, lower case and a digit.

The script:
1. creates the internal switch `VbsLab` with NAT;
2. creates both VMs; each boots from the Windows Server ISO plus a small second ISO with an answer file (`lab/unattend-template.xml`), so Windows Setup installs without questions;
3. promotes DC01 to domain controller of `lab.local` and joins SRV01 to the domain, through PowerShell Direct;
4. runs `lab/Initialize-VbsLab.ps1` on DC01, which places the sample VBScripts listed in `lab/expected-findings.csv`;
5. takes a checkpoint `Seeded lab` of both VMs.

While Windows is still installing, the console shows retry messages such as "The credential is invalid" or "The remote session might have ended". That is normal: the script keeps trying until the VM is ready.

## 3. Verify (on DC01, as LAB\Administrator)

```powershell
Get-GPOReport -Name 'Legacy Drive Mappings' -ReportType Xml | Select-String 'MapDrives.vbs'
Get-ADUser -Identity 'labuser1' -Properties ScriptPath | Select-Object Name, ScriptPath
Invoke-Command -ComputerName SRV01 {
    Get-ScheduledTask -TaskPath '\Lab\' | Select-Object TaskName
    Get-ChildItem -Path 'C:\Scripts\Legacy'
}
```

Optional: log on to SRV01 as `LAB\labuser1`. Drives H:, S: and P: should be mapped.

## Reset or remove

- Back to the seeded state: `Restore-VMCheckpoint -VMName DC01, SRV01 -Name 'Seeded lab' -Confirm:$false`
- Remove the lab completely:
  ```powershell
  Stop-VM -Name DC01, SRV01 -TurnOff -Force
  Remove-VM -Name DC01, SRV01 -Force
  Remove-Item -Path 'C:\VbsLab' -Recurse -Force
  Remove-NetNat -Name 'VbsLabNat' -Confirm:$false
  Remove-VMSwitch -Name 'VbsLab' -Force
  ```

## Troubleshooting

- If `Initialize-VbsLab.ps1` fails on the SRV01 part, log on to DC01 in Hyper-V Manager and run it there: `C:\VbsLab\Initialize-VbsLab.ps1`.
- If `cscript.exe` reports that VBScript is not available: `Add-WindowsCapability -Online -Name 'VBSCRIPT~~~~'`.
