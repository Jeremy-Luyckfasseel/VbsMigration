# Design experiments

Before building the module, each main part got a small trial: how to convert, how to validate and how to find VBScript. This page shows what was tried, what came out and what was chosen.

The trial scripts are in `experiments/`. They are not part of the module. The convert and validate trials run in GitHub Actions on every push, in Windows PowerShell 5.1 and PowerShell 7, with the same results in both.

## 1. Converting

Options: an online AI converter, one regular expression per statement, or a tokenizer written for this project.

```powershell
.\experiments\convert\Compare-ConvertTrial.ps1
```

### Regular expressions and tokenizer

Eleven `MapNetworkDrive` lines (`mapdrive-cases.psd1`) went through both versions.

| Line | Regex | Tokenizer |
|---|---|---|
| Plain path | Correct | Correct |
| User name added with `&` | Correct | Correct |
| Other spacing and lower case | Correct (after a fix) | Correct |
| Comment after the statement | Correct | Correct |
| Apostrophe inside the text | Correct | Correct |
| `&` inside the text | Correct | Correct |
| `$` inside the text | Correct | Correct |
| Two statements on one line with `:` | Marked for review | Correct |
| Extra arguments (user, password) | Correctly marked for review | Correctly marked for review |
| Function call in the path | Correctly marked for review | Correctly marked for review |
| Built-in function without `()`, such as `Date` | **Wrong** | **Wrong** |

| | Regex | Tokenizer |
|---|---|---|
| Lines of code (without comments and blank lines) | about 50 | about 75 |
| Covers | everything in the five sample scripts that the MVP supports | `MapNetworkDrive` only |

The five sample scripts through the regex version:

| Script | Lines for review | As expected? |
|---|---|---|
| `MapDrives.vbs` | 0 | Yes, fully converted |
| `CopyDefaults.vbs` | 0 | Yes, fully converted |
| `CleanupTemp.vbs` | 1 (registry) | Yes, review needed |
| `NetlogonLogon.vbs` | 4 (printers in a loop) | Yes, review needed |
| `Inventory.vbs` | 5 (WMI) | Yes, nothing useful to convert |

What the trial taught:

- **Upper and lower case.** The first regex version turned `net.computername` into two variables that don't exist. In PowerShell `-match` ignores case, but `[regex]::Matches()` does not. `(?i)` fixes it.
- **Unknown names.** Both versions turn `& Date` into `$Date`, an empty variable, without a warning. The module must only accept a variable name that got a value earlier in the script, and mark everything else for review.
- **Single quotes.** VBScript never replaces variables inside text, PowerShell does so between double quotes. The converted text therefore goes between single quotes, so a path with `$` stays intact.
- **`-Scope Global`.** According to the `New-PSDrive` documentation, a drive mapped inside a script disappears when the script ends, even with `-Persist`, unless `-Scope Global` is added. Logon scripts need this.

### AI converter

[codeconvert.ai](https://www.codeconvert.ai/vbscript-to-powershell-converter), without extra instructions. The free version allows two conversions a day, so the scripts are being done over a few days. The output is in `experiments/convert/ai-converter/`.

| Script | Result |
|---|---|
| `MapDrives.vbs` (22 December 2026) | Looks correct, not run yet. PSScriptAnalyzer reports nothing. It still uses the old `WScript.Network` and `FileSystemObject` objects, not PowerShell commands such as `New-PSDrive`. |
| `CopyDefaults.vbs`, `NetlogonLogon.vbs`, `CleanupTemp.vbs`, `Inventory.vbs` | To do |

![Output of the AI converter for MapDrives.vbs](images/ai-converter-MapDrives.jpg)

- **Privacy.** Every script goes to an outside company. On 9 December 2026 this converter [reported a break-in](https://www.codeconvert.ai/bulletins/december-2026-security-incident) in which code sent to its free tools was exposed. Company scripts contain server names, paths and sometimes passwords. This test only used lab scripts with made-up names.
- **Scale.** It converts one script at a time and doesn't know where the script runs.

### Choice

Regular expressions. For statements on one line they give the same results as the tokenizer, with less code. The only difference, two statements on one line, ends safely in review.

## 2. Validating

Options: PSScriptAnalyzer or the PowerShell parser, which turns a script into a syntax tree (AST). The last column is a small check of our own on that tree: does every command that is called exist?

```powershell
.\experiments\validate\Compare-ValidateTrial.ps1
```

| Fault in the script | PSScriptAnalyzer | Parser | Own check on the AST |
|---|---|---|---|
| None (correct script) | - | - | - |
| Missing closing brace | Found | Found | - |
| Missing closing quote | Found | Found | - |
| VBScript left: `If ... Then` | Found | Found | Found |
| VBScript left: `Set x = ...` | Found | - | - |
| VBScript left: `objFSO.CreateFolder "..."` | - | - | Found |
| Alias instead of the full command | Found | - | - |
| Variable that is never used | Found | - | - |
| Typo in the command name | - | - | Found |
| Joined text without parentheses | - | - | - |
| Correct code, wrong folder | - | - | - |

What the trial taught:

- PSScriptAnalyzer reports everything the parser reports, plus bad habits such as aliases.
- A clean result does not prove that a script works. A leftover VBScript method call is valid PowerShell syntax, so nothing complains until the script runs.
- The last two faults are only visible when the script runs.

### Choice

PSScriptAnalyzer. The faults it misses are covered in two other places: the converter marks every line it doesn't recognise, so leftover VBScript can't slip through, and Pester tests run converted scripts and check the result.

## 3. Finding

Options: `Select-String`, the GroupPolicy module, `Get-ScheduledTask` and Sysmon logs. Two simple ones were added during the trial: searching for `.vbs` files by name, and reading the logon script field of each user in Active Directory. Run on DC01 in the [test lab](lab-setup.md) on 22 December 2026, in Windows PowerShell 5.1:

```powershell
.\experiments\discover\Compare-DiscoverTrial.ps1 -IncludeSysmon
```

What each method found of the seven known places in `lab/expected-findings.csv`:

| Known place | `.vbs` file search | `Select-String` | GroupPolicy | `Get-ScheduledTask` | User logon script | Sysmon |
|---|---|---|---|---|---|---|
| GPO logon script `MapDrives.vbs` | Yes | Yes, in `scripts.ini` | Yes, with the GPO name | - | - | - |
| `NetlogonLogon.vbs` in NETLOGON | Yes | - | - | - | Yes, with the user | - |
| Scheduled task that runs `CleanupTemp.vbs` | - | - | - | Yes | - | Yes |
| `CleanupTemp.vbs` in the script folder | Yes | - | - | - | - | - |
| `CopyDefaults.vbs` in the script folder | Yes | - | - | - | - | - |
| `Inventory.vbs` in the script folder | Yes | - | - | - | - | - |
| `run-legacy.cmd`, which calls `Inventory.vbs` | - | Yes | - | - | - | - |
| **Time** | 3.4 s | 3.8 s | 7.4 s | 8.8 s | 0.1 s | 52.6 s, including the installation |

What the trial taught:

- **No method finds everything.** A file search shows which scripts exist. The other methods show who starts them.
- **SYSVOL contains a link.** The first run found nothing on DC01. `\\lab.local\SYSVOL\lab.local` is a junction, and `-Recurse` doesn't follow links: from `\\lab.local\SYSVOL` it finds 0 files, from inside `\\lab.local\SYSVOL\lab.local` it finds 8. There was no error message, so the module must start inside the link.
- **Windows uses VBScript too.** Both servers have a built-in task, `CleanupOldPerfLogs`, that runs a `.vbs` file. The report should show that such tasks belong to Windows.
- **Sysmon only sees what runs while it is watching.** It saw the one script that was started during the test. A script that runs once a year would be missed for a year. It also has to be installed on every server.

### Choice

The `.vbs` file search, `Select-String`, the GroupPolicy module and `Get-ScheduledTask`, plus the logon script field of users. Together they find all seven places. Sysmon is dropped: it needs an installation on every server and a long wait.
