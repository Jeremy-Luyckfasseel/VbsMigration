# Test results

The proposal lists seven requirements for the basic version. This page shows how each one was tested.

- **Lab:** `lab/Test-VbsLab.ps1` on DC01 (Windows Server 2025, Windows PowerShell 5.1, PSScriptAnalyzer 1.25.0), 22 December 2026. Repeated on 27 December with commit `dc284bc`, with the same result. Sections 2 and 7 are from 22 December, section 3, the whole run and `-Select` from 27 December.
- **Pester:** the tests in `Tests/`, run by GitHub Actions on every push in Windows PowerShell 5.1 and PowerShell 7.

| # | Requirement | Tested with | Result |
|---|---|---|---|
| 1 | Finds every VBScript reference placed on DC01 and SRV01 | Lab, compared with `lab/expected-findings.csv` | 7 of 7 found, with the right status |
| 2 | Continues when a server can't be reached, and reports it | Lab, with a server that doesn't exist; Pester | Error and log line for `SRV99`, same findings for the other servers |
| 3 | Converts sample scripts with only supported code | Pester; two converted scripts run in the lab | Passed for the statements in the README, see below |
| 4 | Marks every unsupported line, and never calls such a script fully converted | Pester | Passed, also for loops, functions and `If` blocks with an unknown condition |
| 5 | Leaves the original scripts unchanged | Lab and Pester, hash before and after | 8 of 8 files unchanged |
| 6 | Fully converted scripts have no PSScriptAnalyzer errors; review scripts are blocked | Pester; the converter checks every script itself | Passed |
| 7 | Scans the servers in parallel | Lab, scan times in the log | The times overlap, see below |

## 1. Found in the lab

| Source | Script | Expected | Actual |
|---|---|---|---|
| GPO Logon script | `MapDrives.vbs` | FullyConverted | FullyConverted |
| User logon script | `NetlogonLogon.vbs` | ReviewNeeded | ReviewNeeded |
| Scheduled task | `CleanupTemp.vbs` | ReviewNeeded | ReviewNeeded |
| Script folder | `CleanupTemp.vbs` | ReviewNeeded | ReviewNeeded |
| Script folder | `CopyDefaults.vbs` | FullyConverted | FullyConverted |
| Script folder | `Inventory.vbs` | NotConvertible | NotConvertible |
| Reference in a file | `run-legacy.cmd` | Reference | Reference |

It also found the two logon scripts as files in SYSVOL, and on both servers a task from Windows itself, `CleanupOldPerfLogs`.

## 2. A server that can't be reached

`SRV99` was added to the server list. The scan returned the same 11 places in 2.2 seconds. From the log (first line shortened):

```text
12:43:25.107 [WARNING] Server scan: [SRV99] Connecting to remote server SRV99 failed with the following error message : ... Cannot find the computer SRV99.
12:43:25.114 [ERROR] SRV99: not scanned
```

## 3. Converted scripts run in the lab

The two scripts with the status `FullyConverted` were run in Windows PowerShell 5.1 as `LAB\Administrator`.

| Script | Run on | Result |
|---|---|---|
| `CopyDefaults.ps1` | SRV01 | Created `C:\Scripts\Legacy\app-SRV01.ini`, with the same content as `app.ini` |
| `MapDrives.ps1` | DC01 | Mapped H: and S:, and created `H:\Documents` |

The mapped drives, from `Win32_LogicalDisk`:

```text
H: = \\SRV01\Home\Administrator
S: = \\SRV01\Shared
```

`Administrator` had no home folder in the lab, so `C:\Shares\Home\Administrator` was created on SRV01 first. The drives were removed after the test.

This was with the network drive rules of 27 December. They were changed on 29 December, see [Comparing the old and the new script](#comparing-the-old-and-the-new-script).

One difference: `MapDrives.ps1` also prints the new drives and the new folder. The VBScript prints nothing.

## 7. Parallel scan

```text
12:43:20.863 [INFO] DC01: scanned from 11:43:11.346 to 11:43:13.099 UTC, 0 script(s), 0 reference(s), 1 task(s)
12:43:20.875 [INFO] SRV01: scanned from 11:43:11.339 to 11:43:20.783 UTC, 3 script(s), 1 reference(s), 2 task(s)
```

SRV01 started 7 milliseconds before DC01 and was still busy when DC01 finished.

## The whole run with one command

`Invoke-VbsMigration` with the example configuration took 6.3 seconds in the lab:

```text
Places         : 11
Files          : 8
FullyConverted : 2
ReviewNeeded   : 2
NotConvertible : 3
Reference      : 1
Failed         : 0
ReadinessScore : 33
Report         : C:\VbsMigration\Output\report.html
```

## Choosing scripts with -Select

Tried by hand on DC01, because the Pester tests use a stand-in for the window. The window showed all 11 places. `MapDrives.vbs` (the row of the GPO) and `CopyDefaults.vbs` were chosen, and only those two were converted:

```text
Places         : 2
Files          : 2
FullyConverted : 2
ReviewNeeded   : 0
NotConvertible : 0
Reference      : 0
Failed         : 0
ReadinessScore : 100
Report         : C:\VbsMigration\Output\report.html
```

## Comparing the old and the new script

`Compare-VbsScript` was tested with real scripts on GitHub Actions, 29 December 2026, in Windows PowerShell 5.1 and PowerShell 7. The GitHub computer connected to itself, so it stood in for the test VM.

| Test | Result |
|---|---|
| A script that copies a file, creates a folder and deletes a file | `Same`, and the folder was put back |
| The same kind of script, with a wrong folder name put in the new version | `Different`, with the name of the wrong folder |
| Only the old version gives an error | `Different` |
| Both versions give an error and change nothing | `NoEffect` |
| A script that maps a network drive | First `Different`, `Same` after the fix below |

**What it found.** The first version of the network drive rules did not do the same as VBScript:

| VBScript | First version | Problem | Now |
|---|---|---|---|
| `MapNetworkDrive` | `New-PSDrive -Persist` | Windows also remembers the drive for the next logon. Mapping a letter that is in use gives an error, and then a converted script stops. So a logon script may fail at the second logon. | The same command, and then the drive is removed from the list that Windows remembers (`HKCU:\Network`) |
| `RemoveNetworkDrive` | `Remove-PSDrive` | Gives no error, but a drive that was mapped before the script started stays connected | `Remove-SmbMapping` |

The options were tried on GitHub Actions, with every script in a new PowerShell process:

| Command | Remembered by Windows | Result |
|---|---|---|
| `New-PSDrive -Persist` | Yes | Rejected |
| `New-SmbMapping -Persistent $false` | No | Rejected: users report that Explorer doesn't show the drive until it restarts (README, source 49). Not tested here |
| `net.exe use /persistent:no` | No | Works, but its errors have to be turned into PowerShell errors |
| `New-PSDrive -Persist`, then remove it from `HKCU:\Network` | No | Chosen |

One small difference is left: `Remove-SmbMapping` also makes Windows forget a remembered drive, VBScript doesn't.

### In the lab

On 29 December 2026 with commit `ae2fb5a`. SRV01 was the test VM, and `C:\Scripts` and `C:\Shares` were the folders to compare. Before that, the lab check gave the same result as on 27 December: 7 of 7 right, original files unchanged.

| Script | Session from DC01 (`-ComputerName`) | Session from the Hyper-V host (`-VMName`) | What both versions changed |
|---|---|---|---|
| `MapDrives.vbs` | `Same` | `Same` | Mapped H: and S:, created the folder `Documents` in the home folder |
| `CopyDefaults.vbs` | `Same` | `Same` | Created `app-SRV01.ini` |

Afterwards the files in `C:\Scripts` were unchanged, and no mapped drives were left on SRV01.

### Exit codes

`cscript.exe` returns exit code 0 when a VBScript stops with an error. That's why `Compare-VbsScript` looks at the error messages instead.

## A converted script as a real logon script

On 30 December 2026 a GPO started the converted `MapDrives.ps1` for the normal user `labuser1` on SRV01. The script came straight from the output folder, without changes. SRV01 was restarted before every logon, and `labuser1` was logged on automatically.

| Logon | Script started by | Result | Script time |
|---|---|---|---|
| 1 | The original GPO: `MapDrives.vbs` | H:, S: and `H:\Documents` | Less than 1 second |
| 2 | A temporary GPO: `MapDrives.ps1` | The same | 7 seconds |
| 3 | The same temporary GPO, second logon | The same | 8 seconds |

- **Mapped drives:** H: was `\\SRV01\Home\labuser1` and S: was `\\SRV01\Shared`, read in the desktop session of `labuser1`. Windows didn't remember them after any of the logons.
- **Made by the new script:** the link of the original GPO was off during logons 2 and 3. `Documents` was deleted before logon 2, and made again by `labuser1` while the script ran.
- **Drive P:** was there at all three logons. It fits `NetlogonLogon.vbs`, which is still set on the user account and maps P: to that folder.

From the event logs of SRV01 at logon 2:

```text
14:38:37 [4018] Starting Logon script for LAB\labuser1.
14:38:39 [400]  -ExecutionPolicy ByPass -File MapDrives.ps1
14:38:45 [5018] Completed Logon script for LAB\labuser1 in 7 seconds.
```

So Windows starts a PowerShell logon script from a GPO with the execution policy `ByPass`.

**One check failed.** The test also wanted to show that H: and S: were not there before the script. It looked about 30 seconds after the script had finished, so the drives were already there, with the old script too. That the script mapped them follows from the points above, not from a direct look.

The temporary GPO was made with commands, not in the Group Policy editor. Afterwards the lab was put back and checked: the original scripts were unchanged.

## Not tested yet

- Converted printer commands on a real printer. The lab has no shared printer, so the tests only compare the text.

The Pester tests also run converted scripts that create, copy and delete files, change the registry, and map and remove a network drive. For the drive, the share `C$` of the GitHub Actions computer stands in for a file server.
