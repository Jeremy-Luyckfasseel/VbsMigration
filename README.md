# VbsMigration

A PowerShell module that finds where VBScript is used in a Windows/Active Directory environment, inventories it, converts common patterns to PowerShell and validates the result.

> Status: work in progress. Only the module skeleton exists so far.

## Why

Microsoft is deprecating VBScript: it is an optional feature since Windows 11 24H2, will be disabled by default around 2027 and removed later. Many companies still run VBScript logon scripts from GPOs, scheduled tasks and script folders. This module helps find them and move them to PowerShell.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7
- Modules: `ActiveDirectory`, `GroupPolicy` (RSAT), `PSScriptAnalyzer`, `Pester` 5 (tests only)

## Installation

```powershell
git clone https://github.com/Jeremy-Luyckfasseel/VbsMigration.git
Import-Module .\VbsMigration\VbsMigration.psd1
```

## Configuration

Copy `Config/VbsMigration.config.example.psd1` to `Config/VbsMigration.config.psd1` and set the servers, scan sources and output folders.

## Project structure

| Path | Contents |
|---|---|
| `VbsMigration.psd1` | Module manifest (version, exported functions) |
| `VbsMigration.psm1` | Loads all functions from `Public` and `Private` |
| `Public/` | Commands for the user, one function per file |
| `Private/` | Internal helper functions |
| `Config/` | Example configuration file |
| `Tests/` | Pester tests, run by GitHub Actions on every push |
| `lab/` | Test lab: build script, answer file, sample VBScripts and the script that places them |
| `docs/` | Documentation: lab setup guide and design experiments |
| `experiments/` | Small trials behind the design choices, not part of the module |

## Design choices

How the options for converting, validating and finding were compared: [docs/design-experiments.md](docs/design-experiments.md).

## Test lab

See [docs/lab-setup.md](docs/lab-setup.md).

## Running the tests

```powershell
Invoke-Pester -Path .\Tests
Invoke-ScriptAnalyzer -Path . -Recurse
```

## Sources

1. Microsoft, *VBScript deprecation: Timelines and next steps*, Windows IT Pro Blog, 2024. https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-timelines-and-next-steps/4148301
2. Microsoft, *VBScript deprecation: Detection strategies for Windows*, Windows IT Pro Blog, 2025. https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-detection-strategies-for-windows/4414325
3. Microsoft Learn, *Converting VBScript to Windows PowerShell*. https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-powershell-1.0/ee156799(v=technet.10)
4. Microsoft Learn, *How to write a PowerShell module manifest*. https://learn.microsoft.com/en-us/powershell/scripting/developer/module/how-to-write-a-powershell-module-manifest
5. Microsoft Learn, *PSScriptAnalyzer overview*. https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/overview
6. Pester documentation. https://pester.dev
7. GitHub Docs, *Building and testing PowerShell*. https://docs.github.com/en/actions/use-cases-and-examples/building-and-testing/building-and-testing-powershell
8. Microsoft Learn, *Install Active Directory Domain Services (PowerShell)*. https://learn.microsoft.com/en-us/windows-server/identity/ad-ds/deploy/install-active-directory-domain-services--level-100-
9. Microsoft Learn, *Set up a NAT network for Hyper-V*. https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/user-guide/setup-nat-network
10. Microsoft Learn, *Register-ScheduledTask*. https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/register-scheduledtask
11. Course example module *SCVMMObjectManagement* (G. Coulommier, EhB) for the module structure.
12. Microsoft Learn, *PowerShell Direct: manage Windows virtual machines*. https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/user-guide/powershell-direct
13. Microsoft Learn, *Answer files (unattend.xml)*. https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/update-windows-settings-and-scripts-create-your-own-answer-file-sxs
14. Microsoft Learn, *Windows Setup automation overview (answer file search order)*. https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-automation-overview
15. Microsoft Learn, *IMAPI2 file system image (MsftFileSystemImage)*. https://learn.microsoft.com/en-us/windows/win32/api/imapi2fs/nn-imapi2fs-ifilesystemimage
16. Microsoft Learn, *Msvm_Keyboard class (TypeKey)*. https://learn.microsoft.com/en-us/windows/win32/hyperv_v2/msvm-keyboard
17. Microsoft Learn, *New-PSDrive* (`-Persist` and `-Scope Global`). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/new-psdrive
18. Microsoft Learn, *Parser.ParseInput method*. https://learn.microsoft.com/en-us/dotnet/api/system.management.automation.language.parser.parseinput
19. Microsoft Learn, *Sysmon (Sysinternals)*. https://learn.microsoft.com/en-us/sysinternals/downloads/sysmon
20. CodeConvert AI, *VBScript to PowerShell converter*, used in the design experiments. https://www.codeconvert.ai/vbscript-to-powershell-converter
21. CodeConvert AI, *CodeConvert security incident, December 2026*. https://www.codeconvert.ai/bulletins/december-2026-security-incident
