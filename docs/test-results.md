# Test results

The proposal lists seven requirements for the basic version. This page shows how each one was tested.

- **Lab:** `lab/Test-VbsLab.ps1` on DC01 (Windows Server 2025, Windows PowerShell 5.1, PSScriptAnalyzer 1.25.0), 22 December 2026.
- **Pester:** the tests in `Tests/`, run by GitHub Actions on every push in Windows PowerShell 5.1 and PowerShell 7.

| # | Requirement | Tested with | Result |
|---|---|---|---|
| 1 | Finds every VBScript reference placed on DC01 and SRV01 | Lab, compared with `lab/expected-findings.csv` | 7 of 7 found, with the right status |
| 2 | Continues when a server can't be reached, and reports it | Lab, with a server that doesn't exist; Pester | Error and log line for `SRV99`, same findings for the other servers |
| 3 | Converts sample scripts with only supported code | Pester | Passed for the statements in the README |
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

## 7. Parallel scan

```text
12:43:20.863 [INFO] DC01: scanned from 11:43:11.346 to 11:43:13.099 UTC, 0 script(s), 0 reference(s), 1 task(s)
12:43:20.875 [INFO] SRV01: scanned from 11:43:11.339 to 11:43:20.783 UTC, 3 script(s), 1 reference(s), 2 task(s)
```

SRV01 started 7 milliseconds before DC01 and was still busy when DC01 finished.

## Not tested yet

- The converted scripts were not run in the lab. The Pester tests do run converted scripts that create, copy and delete files, change the registry, and map and remove a network drive. For the drive, the share `C$` of the GitHub Actions computer stands in for a file server.
