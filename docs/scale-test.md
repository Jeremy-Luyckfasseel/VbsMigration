# Scale test

The test lab has two servers and eight files. That shows that the module works, not how it behaves with a lot of scripts and servers. This test measures that with up to 10,000 scripts and 100 simulated servers, and checks every result.

## The 100 servers are simulated

They are 100 names (`SIM001` to `SIM100`) for one Windows computer of GitHub Actions with 4 processors.

| Real | Not real |
|---|---|
| A separate PowerShell Remoting connection and process for every server | All servers share the same processors, memory and disk |
| Every script is read through the share of its server, such as `\\SIM001\C$` | There is no network between the servers |
| The normal commands of the module, without mocks | SYSVOL, GPOs and user accounts are not in this test, because there is no domain |

So the test shows whether the module handles these numbers without mistakes, and which parts are slow. It does not predict the time in a real company.

The scripts are made from the five samples of the lab. Each one has its own number in the text, so no two scripts in a folder are the same. The servers all show the same folder with 100 scripts.

## Results

Measured on 27 December 2026, twice, on different GitHub computers. *Before* is commit `f1ab64f`, *after* is the version with the improvements below. The times are seconds, first run / second run.

| Test | 5.1 before | 5.1 after | 7 before | 7 after |
|---|---|---|---|---|
| Convert 10,000 scripts on one computer | 156 / 256 | 70 / 101 | 64 / 37 | 47 / 30 |
| Search 100 servers, 10,000 scripts | 73 / 70 | 53 / 67 | 108 / 36 | 120 / 35 |
| The same search, with 40 other servers switched off | 90 / 89 | 55 / 78 | 106 / 78 | 101 / 48 |
| Search 1 server with 100,000 other files | - / 9 | - / 3 | - / 6 | - / 4 |
| Whole run with `Invoke-VbsMigration`: 100 servers, 10,000 scripts | 243 / 375 | 173 / 275 | 180 / 109 | 175 / 89 |

- **Correct:** every search found all 10,000 scripts, before and after. Every script that was converted got the status that belongs to its sample. The whole run left the originals unchanged (hash before and after).
- **Same result:** for 1,000 scripts, `report.csv` is exactly the same before and after the improvements.
- **Even growth:** converting 100, 1,000 and 10,000 scripts took 0.9, 6.5 and 70 seconds in PowerShell 5.1. Ten times more scripts take about ten times longer.
- **The search times vary a lot**, up to three times between two runs of the same test. One computer plays all the servers, so its processors are the limit. Only the improvement for converting in 5.1 is clearly bigger than that variation. The other two were measured separately, see below.

## What was slow, and what changed

Each part was measured separately first. Only these three were worth changing.

**1. Starting PSScriptAnalyzer for every script.** For 500 scripts in PowerShell 5.1 this took 7 of the 12 seconds. Checking with one rule took as long as checking with all rules, so the time went to the start and not to the check. `Convert-VbsScript` now starts it once and gives it the scripts one by one, with a steppable pipeline. In a separate measurement, 500 checks went from 4.7 to 0.2 seconds in 5.1, and from 1.2 to 0.7 seconds in PowerShell 7.

**2. Waiting for servers that are switched off.** Such a server keeps its place for about 21 seconds, and PowerShell handles 32 servers at the same time by default. Connecting to 40 servers that are off took 42 seconds with 32 at a time, and 21 seconds with 64. The number is now the setting `ThrottleLimit` in the configuration file.

**3. Folders with many other files.** The search looked at every file in PowerShell. Now `-Filter` lets Windows skip the files that are not scripts. In a folder with 30,000 other files that part went from 1.7 to 0.2 seconds in PowerShell 5.1, and from 0.8 to 0.1 seconds in PowerShell 7.

## Tried, but not changed

| Idea | Result | Why not |
|---|---|---|
| Build the patterns of the conversion rules once, instead of for every line | 0.3 of 12 seconds for 500 scripts | Too little |
| Give up after 10 seconds on a server that doesn't answer | 16 to 19 seconds instead of 21 | Too little, and a slow server could be skipped |
| `-Include` instead of `-Filter` | Slower than the old search | |
| Convert several scripts at the same time | Not tried | It makes the code a lot harder, and the time is fine without it |

## Repeat the test

The workflow `Scale test` does everything, for this version and for the version before the improvements (`f1ab64f`). Start it by hand under **Actions**. It takes about 40 minutes.

Only the part without servers, on any computer:

```powershell
.\experiments\scale\Measure-VbsScale.ps1 -ScriptCount 100, 1000 | Format-Table
```

`Initialize-SimulatedServer.ps1` makes the simulated servers. It lowers security settings, so it refuses to run outside GitHub Actions.
