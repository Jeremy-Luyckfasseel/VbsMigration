# VbsMigration

A PowerShell module that finds where VBScript is used in a Windows/Active Directory environment, inventories it, converts common patterns to PowerShell and validates the result.

> Status: the basic version and the first five extras from the proposal are complete. The sixth extra, replacing scripts automatically in the GPO or scheduled task, was dropped on the advice of the teacher. You put the new scripts in place yourself.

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

## Usage

One command does the whole run with the settings from the configuration file:

```powershell
Invoke-VbsMigration -ConfigPath .\Config\VbsMigration.config.psd1
```

It returns a summary, such as this one for the scripts in the test lab:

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

`Places` counts every place where VBScript was found, `Files` counts each file once. `ReadinessScore` is the percentage of the files that was fully converted, without the scripts that belong to Windows itself (two of the eight here). It shows how far the conversion is. Before you turn VBScript off, the new scripts still have to be tested and put in place. The details are in `report.html` and `report.csv`.

Add `-Select` to choose the scripts yourself. Everything that was found appears in a window. Select rows with Ctrl+click and click OK. Only those scripts are converted and end up in the report.

The steps can also be used one by one, for example to convert only a part of what was found:

```powershell
Find-VbsUsage -ConfigPath .\Config\VbsMigration.config.psd1 |
    Where-Object Server -eq 'SRV01' |
    Convert-VbsScript -OutputPath C:\VbsMigration\Output |
    New-VbsMigrationReport -OutputPath C:\VbsMigration\Output
```

Only a folder on this computer, without a configuration file: `Find-VbsUsage -Path C:\Scripts`.

Add `-WhatIf` to see what would be written. A second run doesn't overwrite converted scripts unless you add `-Force`. The original scripts are never changed. `Get-Help <command> -Full` explains every parameter.

| Status | Meaning | Result |
|---|---|---|
| `FullyConverted` | Every line was recognised. This does not prove that the script behaves the same. | `.ps1` |
| `ReviewNeeded` | At least one line was not converted, or PSScriptAnalyzer found an error. | `.review.ps1` that refuses to run until someone has checked it |
| `NotConvertible` | Nothing in the script can be converted. | Only in the report |
| `Reference` | Not a VBScript, but a file that mentions one, such as a `.cmd`. Change it by hand. | Only in the report |
| `Failed` | The script could not be read or written. The report shows why. | Only in the report |

### Where it searches

| Source | Finds |
|---|---|
| `Sysvol` | `.vbs` files in SYSVOL and NETLOGON, and `.cmd`, `.bat`, `.ps1` and `.xml` files there that mention one |
| `LogonScripts` | Scripts set in a GPO (logon, logoff, startup, shutdown) or on a user account |
| `ScheduledTasks` | Tasks that start a `.vbs` file, on every server. Tasks from Windows itself are labelled |
| `Folders` | `.vbs` files in these folders on every server, and `.cmd`, `.bat` and `.ps1` files that mention one |

The servers are scanned at the same time with PowerShell Remoting. When a server or source fails, the others continue and the problem is shown and logged. The same script can be in the report more than once: as a file, and for each place that starts it. It is converted once.

### What is converted

- `MapNetworkDrive`, `RemoveNetworkDrive`, `CreateFolder`, `CopyFile`, and the user name, computer name and domain
- A drive that is removed with `RemoveNetworkDrive` is also forgotten by Windows, which VBScript doesn't do
- `DeleteFile`. When no file matches a pattern such as `*.tmp`, VBScript gives an error and PowerShell doesn't
- Registry: `RegWrite` (text and `REG_DWORD`), `RegRead` and `RegDelete` of one value under `HKLM` or `HKCU`
- Environment variables with `ExpandEnvironmentStrings`
- Printers: `AddWindowsPrinterConnection` and `RemovePrinterConnection`
- Text variables, such as `strPath = "\\SRV01\Shared"`. A name that didn't get a value earlier in the script goes to review
- `If ... Then ... [ElseIf ...] [Else ...] End If`, also nested or on one line, with `FolderExists`, `FileExists`, `=` or `<>` as condition
- Error handling: `On Error GoTo 0`, `Err.Clear` and checks such as `If Err.Number <> 0 Then`
- `On Error Resume Next`, as an approximation: the report shows a warning

A block that isn't supported, such as a loop, a function or an `If` with an unknown condition, goes to review as a whole. That way no statement loses its condition.

VBScript stops at the first error, unless the script says otherwise. PowerShell continues after most errors, so every converted script starts with `$ErrorActionPreference = 'Stop'`.

### Comparing the old and the new script

`FullyConverted` means that every line was recognised, not that the new script does the same. `Compare-VbsScript` tests that: it runs both versions on a test VM and compares what they changed.

```powershell
$session = New-PSSession -ComputerName SRV01        # the test VM
Import-Csv C:\VbsMigration\Output\report.csv |
    Where-Object Status -eq 'FullyConverted' |
    Sort-Object -Property Path -Unique |
    Compare-VbsScript -Session $session -Folder C:\Scripts
```

**The scripts really run.** Use a test VM that you can throw away, and make a checkpoint first. The command asks for confirmation for every script. Add `-Confirm:$false` to skip that.

`-Folder` names the folders on the test VM that the scripts may change. They are put back after each script, so both start from the same situation.

| Result | Meaning |
|---|---|
| `Same` | Both made the same changes |
| `Different` | The changes differ, or only one of the two gave an error |
| `NoEffect` | Neither changed anything that is compared, so the test proves nothing. For example when the files that the script needs are not on the test VM |
| `Failed` | The comparison itself didn't work |

It compares folders, the contents of files, and network drives (also whether Windows remembers them for the next logon). It doesn't compare the registry, printers or anything outside `-Folder`, and doesn't put those back either.

### Adding a conversion rule

Every VBScript statement has its own file in `Rules/`. To support a new one, add a file and a test:

| Key | Contents |
|---|---|
| `Name` | Name of the rule |
| `Pattern` | Regular expression for the whole statement. `VALUE` stands for an argument: text, the user or computer name, an environment variable, a variable, or several of these joined with `&` |
| `Values` | Names of the groups that hold such an argument and must be translated |
| `Template` | The PowerShell command. `{path}` is replaced by the group named `path`. Empty when nothing has to be written |
| `Declaration` | Optional. `$true` when the statement does nothing by itself, such as `Dim` |
| `Warning` | Optional. Text for the report when the translation is only an approximation |

## Configuration

Copy `Config/VbsMigration.config.example.psd1` to `Config/VbsMigration.config.psd1` and set the domain, servers, scan sources and folders. `ThrottleLimit` is the number of servers that are scanned at the same time (32 when you leave it out). The log is written to `LogPath`, one file per day.

You need administrator rights on the servers, because their files are read through the administrative share (`\\SRV01\C$`).

## Project structure

| Path | Contents |
|---|---|
| `VbsMigration.psd1` | Module manifest (version, exported functions) |
| `VbsMigration.psm1` | Loads all functions from `Public` and `Private` |
| `Public/` | Commands for the user, one function per file |
| `Private/` | Internal helper functions |
| `Rules/` | Conversion rules, one file per VBScript statement |
| `Config/` | Example configuration file |
| `Tests/` | Pester tests, run by GitHub Actions on every push |
| `lab/` | Test lab: build script, answer file, sample VBScripts and the script that places them |
| `docs/` | Documentation: analysis, lab setup guide, design experiments, test results and scale test |
| `experiments/` | Small trials behind the design choices and the scale test, not part of the module |

## Analysis

The situation in a company with old VBScripts, a SWOT, and what I learned since the proposal: [docs/analysis.md](docs/analysis.md).

## Design choices

How the options for converting, validating and finding were compared: [docs/design-experiments.md](docs/design-experiments.md).

## Test results

The seven requirements for the basic version, and how each was tested: [docs/test-results.md](docs/test-results.md).

How the module behaves with 10,000 scripts and 100 simulated servers: [docs/scale-test.md](docs/scale-test.md).

## Test lab

See [docs/lab-setup.md](docs/lab-setup.md). `lab/Test-VbsLab.ps1` runs the module in the lab and compares the result with the answer key, `lab/expected-findings.csv`.

## Running the tests

```powershell
Invoke-Pester -Path .\Tests
Invoke-ScriptAnalyzer -Path . -Recurse
```

## Use of AI

I used Claude, an AI assistant from Anthropic, to help with programming, testing and documentation. A large part of the code was written that way.

The module itself contains no AI. It converts scripts with the fixed rules in `Rules/`, so the same script always gives the same result, and it doesn't send scripts to an outside service.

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
22. Microsoft Learn, *CodeGeneration.EscapeSingleQuotedStringContent method*. https://learn.microsoft.com/en-us/dotnet/api/system.management.automation.language.codegeneration.escapesinglequotedstringcontent
23. Microsoft Learn, *about_Character_Encoding* (files with and without a BOM). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_character_encoding
24. Microsoft Learn, *about_Comparison_Operators* (`-ceq` and `-cne`). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_comparison_operators
25. Microsoft Learn, *Handling errors in VBScript* (`On Error Resume Next`). https://learn.microsoft.com/en-us/office/client-developer/access/desktop-database-reference/handling-errors-in-vbscript
26. Microsoft Learn, *CopyFile method* (overwrites by default). https://learn.microsoft.com/en-us/office/vba/language/reference/user-interface-help/copyfile-method
27. Microsoft Learn, *Invoke-Command* (parallel on several computers). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/invoke-command
28. Microsoft Learn, *Get-GPOReport*. https://learn.microsoft.com/en-us/powershell/module/grouppolicy/get-gporeport
29. Pester documentation, *Mocking*. https://pester.dev/docs/usage/mocking
30. Microsoft Learn, *about_Preference_Variables* (`$ErrorActionPreference`). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_preference_variables
31. Microsoft Learn, *about_Automatic_Variables* (`$Error`). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_automatic_variables
32. Microsoft Learn, *New-ItemProperty*. https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/new-itemproperty
33. Microsoft Learn, *Get-ItemPropertyValue*. https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/get-itempropertyvalue
34. Microsoft Learn, *DeleteFile method*. https://learn.microsoft.com/en-us/office/vba/language/reference/user-interface-help/deletefile-method
35. Microsoft Learn, *Environment.ExpandEnvironmentVariables method*. https://learn.microsoft.com/en-us/dotnet/api/system.environment.expandenvironmentvariables
36. Microsoft Learn, *Add-Printer* (`-ConnectionName`). https://learn.microsoft.com/en-us/powershell/module/printmanagement/add-printer
37. Microsoft Learn, *RegWrite Method* (creates keys and values). https://learn.microsoft.com/en-us/previous-versions/windows/internet-explorer/ie-developer/scripting-articles/yfdfhz1b(v=vs.84)
38. Microsoft Learn, *Out-GridView* (`-PassThru`). https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/out-gridview
39. Microsoft Learn, *Remove-SmbMapping*. https://learn.microsoft.com/en-us/powershell/module/smbshare/remove-smbmapping
40. R. Bode, *Mastering the (steppable) pipeline*, PowerShell Community blog, 2023. https://devblogs.microsoft.com/powershell-community/mastering-the-steppable-pipeline
41. Microsoft Learn, *DirectoryInfo.GetFiles method* (`*.abc` also returns `.abcd`). https://learn.microsoft.com/en-us/dotnet/api/system.io.directoryinfo.getfiles
42. IETF, *RFC 5737: IPv4 Address Blocks Reserved for Documentation*. https://www.rfc-editor.org/rfc/rfc5737
43. Microsoft Learn, *Error message when you try to access a server locally by using its FQDN or its CNAME alias* (`DisableLoopbackCheck` and `DisableStrictNameChecking`). https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/accessing-server-locally-with-fqdn-cname-alias-denied
44. Microsoft Learn, *robocopy* (`/E`, `/PURGE`, `/IS` and `/XJ`). https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/robocopy
45. Microsoft Learn, *Return codes used by the Robocopy utility*. https://learn.microsoft.com/en-us/troubleshoot/windows-server/backup-and-storage/return-codes-used-robocopy-utility
46. Microsoft Learn, *cscript* (`//NoLogo`). https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/cscript
47. Microsoft Learn, *Compare-Object*. https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/compare-object
48. Microsoft Learn, *Win32_LogicalDisk class* (`DriveType` 4 is a network drive). https://learn.microsoft.com/en-us/windows/win32/cimwin32prov/win32-logicaldisk
49. Microsoft Tech Community, *New-SmbMapping not showing in Explorer until Explorer process is closed/restarted*, 2022. https://techcommunity.microsoft.com/discussions/windowspowershell/new-smbmapping-not-showing-in-explorer-until-explorer-process-is-closedrestarted/3406784
50. Anthropic, *Claude*, AI assistant, see [Use of AI](#use-of-ai). https://claude.ai
51. Microsoft, *VBScript deprecation: Frequently asked questions*, Windows IT Pro Blog, 2026. https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-frequently-asked-questions/4581478
52. MITRE ATT&CK, *Command and Scripting Interpreter: Visual Basic* (T1059.005). https://attack.mitre.org/techniques/T1059/005/
