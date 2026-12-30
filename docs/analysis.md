# Analysis

This is the analysis from the project proposal, extended with what I learned while building and testing the module. The conclusion at the start was that companies don't know which VBScripts they run. That still holds, and it turned out to be hard to find out as well.

## The situation

The starting point is a company with an Active Directory domain, VBScript logon scripts in GPOs, and scheduled tasks that start `.vbs` files. A typical example is a logon script that maps the H: drive of the user and creates a folder. The people who wrote these scripts often don't work there anymore.

This describes a typical company, not a real one that I studied. The [test lab](lab-setup.md) imitates it on a small scale.

Microsoft is removing VBScript from Windows. If nobody acts, users will one day log on without their drive, and scheduled tasks will stop without a clear message.

## SWOT

The current situation, as described in the proposal:

| Strengths | Weaknesses |
|---|---|
| The scripts work and are rolled out centrally with GPOs | Nobody knows which scripts run where |
| Logon scripts look a lot like each other and are plain text, so they are easy to search | The scripts are spread over SYSVOL, scheduled tasks and local folders on different servers |
| PowerShell is already on every recent Windows computer | No tests, no version control, and the authors have left |
| | Server names and paths are written in the scripts, and there are copies with small differences |
| | `On Error Resume Next` hides errors, so a step that fails isn't noticed today either |

| Opportunities | Threats |
|---|---|
| Move to PowerShell, a replacement that Microsoft recommends | VBScript will be off by default around 2027 and removed later |
| Better error handling and logging than in VBScript | Failures are silent: a user only notices at logon that a drive is missing |
| Clean up old and duplicate scripts, and put them under version control | Converting by hand is slow and easy to get wrong |
| Fewer ways in for attackers, who also use VBScript to run malicious commands (README, source 52) | Nobody dares to change a script when its purpose is unknown |
| | A half converted script can run without errors and still do only half of the work |

## What I learned since the proposal

| In the proposal | What turned out | Effect on the module |
|---|---|---|
| VBScript is off by default around 2027 | Microsoft's FAQ of 11 December 2026 is more precise: off by default in the 2027 feature update of Windows 11 and in Windows Server 2028. Supported versions from 2023 or earlier, such as Windows Server 2022, are not affected (README, source 51). | None. The report doesn't show the Windows version of a server, so you have to check that yourself. |
| Nobody knows which scripts run where | It is also hard to find out. No search method found all seven known places in the lab, and the first search in SYSVOL found nothing, without an error. | It combines five search methods and starts inside the SYSVOL link. |
| The scripts were written by people in the company | Windows uses VBScript too. Both servers in the lab have a built-in task that runs a `.vbs` file. | These tasks get their own label and don't count in the readiness score. |
| PSScriptAnalyzer checks the converted scripts | A clean result doesn't prove that a script works. A leftover VBScript line can be valid PowerShell syntax. | Every line that isn't recognised is marked, and the script is blocked until someone has checked it. |
| The danger is a half converted script | A fully converted script can also behave differently. `New-PSDrive -Persist` makes Windows remember a drive for the next logon, VBScript doesn't. | `Compare-VbsScript` runs the old and the new script and compares what they changed. The rules for network drives were corrected. |
| Failures are silent | `cscript.exe` returns exit code 0 even when a VBScript stops with an error, so the exit code doesn't show that it failed. | `Compare-VbsScript` looks at the error messages instead. |
| Better error handling in PowerShell | Not by itself. VBScript stops at the first error, PowerShell continues after most errors. | Every converted script starts with `$ErrorActionPreference = 'Stop'`. |

The tests behind this are in [design-experiments.md](design-experiments.md) and [test-results.md](test-results.md).

## What this means for the module

The biggest problem is not the translation, but that nobody knows what runs. So the module first finds and lists the scripts, and only then converts them.

| Problem from the analysis | Answer in the module |
|---|---|
| Nobody knows which scripts run where, and they are spread out | `Find-VbsUsage` searches SYSVOL, GPOs, user accounts, scheduled tasks and folders, on all servers at the same time |
| Converting by hand is slow and easy to get wrong | `Convert-VbsScript` uses fixed rules, one file per statement |
| A half converted script looks fine | A status for every script, and a block at the top of scripts that need review |
| Nobody dares to change an unknown script | The original is never changed, and `Compare-VbsScript` shows whether the new script makes the same changes to files, folders and network drives |

The module doesn't solve everything. Server names and paths stay in the converted scripts, copies with small differences are not grouped, and someone still has to put the new scripts in place.
