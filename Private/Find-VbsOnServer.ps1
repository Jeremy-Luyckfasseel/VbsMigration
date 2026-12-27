function Find-VbsOnServer {
    <#
    .SYNOPSIS
        Searches script folders and scheduled tasks on several servers at the same time.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string[]]$ComputerName,

        [string[]]$Folder,

        [switch]$ScheduledTasks,

        # How many servers at the same time. 0 is the default of Invoke-Command: 32.
        [int]$ThrottleLimit
    )

    # This block runs on each server. It only collects text; the findings are made afterwards on this computer.
    $scan = {
        param($Folder, $ScheduledTasks)

        $start   = [datetime]::UtcNow
        $folders = @($Folder | Where-Object { Test-Path -LiteralPath $_ })
        # -Filter lets Windows skip the other files, which is faster than checking every file in PowerShell.
        # In Windows PowerShell 5.1 the filter *.vbs also returns .vbsold, so the extension is checked again below.
        $files   = @(if ($folders) {
            foreach ($type in '*.vbs', '*.cmd', '*.bat', '*.ps1') {
                Get-ChildItem -LiteralPath $folders -Filter $type -Recurse -File
            }
        })

        [pscustomobject]@{
            Scripts    = @($files | Where-Object Extension -EQ '.vbs' | ForEach-Object FullName)
            References = @($files | Where-Object Extension -In '.cmd', '.bat', '.ps1' | Select-String -Pattern '\.vbs\b' |
                ForEach-Object { [pscustomobject]@{ Path = $_.Path; Line = $_.Line.Trim() } })
            Tasks      = @(if ($ScheduledTasks) {
                foreach ($task in Get-ScheduledTask) {
                    foreach ($action in $task.Actions | Where-Object { "$($_.Execute) $($_.Arguments)" -match '\.vbs\b' }) {
                        [pscustomobject]@{
                            Name    = $task.TaskPath + $task.TaskName
                            Command = [Environment]::ExpandEnvironmentVariables("$($action.Execute) $($action.Arguments)")
                        }
                    }
                }
            })
            Start      = $start
            End        = [datetime]::UtcNow
        }
    }

    # With several computer names, Invoke-Command runs the block on them in parallel, at most $ThrottleLimit at a time.
    # An error on one server doesn't stop the others; the errors are collected in $problems.
    $results = @(Invoke-Command -ComputerName $ComputerName -ScriptBlock $scan -ArgumentList $Folder, $ScheduledTasks.IsPresent `
            -ThrottleLimit $ThrottleLimit -ErrorAction SilentlyContinue -ErrorVariable problems)

    foreach ($problem in $problems) { Write-VbsLog -Level WARNING -Message "Server scan: $problem" }

    foreach ($server in $ComputerName | Where-Object { $_ -notin $results.PSComputerName }) {
        Write-VbsLog -Level ERROR -Message "${server}: not scanned"
        Write-Error "$server could not be scanned. The other servers were. See the log for the reason."
    }

    foreach ($result in $results) {
        $server = $result.PSComputerName
        Write-VbsLog -Message ("{0}: scanned from {1:HH:mm:ss.fff} to {2:HH:mm:ss.fff} UTC, {3} script(s), {4} reference(s), {5} task(s)" -f
            $server, $result.Start, $result.End, $result.Scripts.Count, $result.References.Count, $result.Tasks.Count)

        foreach ($path in $result.Scripts) {
            ConvertTo-VbsFinding -Server $server -Source 'Script folder' -Location (Split-Path -Path $path) -Path $path
        }
        foreach ($reference in $result.References) {
            ConvertTo-VbsFinding -Server $server -Source 'Reference in a file' -Location $reference.Line -Path $reference.Path
        }
        foreach ($task in $result.Tasks) {
            # Windows has tasks of its own that use VBScript. They are not the company's to migrate.
            $source = if ($task.Name -like '\Microsoft\*') { 'Scheduled task (Windows)' } else { 'Scheduled task' }
            ConvertTo-VbsFinding -Server $server -Source $source -Location $task.Name -Command $task.Command
        }
    }
}
