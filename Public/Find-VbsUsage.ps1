function Find-VbsUsage {
    <#
    .SYNOPSIS
        Finds VBScript files and the places that start them.
    .DESCRIPTION
        With -ConfigPath it searches everything in the configuration file: SYSVOL, logon scripts, and the
        script folders and scheduled tasks of all servers. The servers are scanned at the same time.
        A source or server that fails is reported, and the search continues with the others.
        With -Path it only searches folders on this computer.
        One script can be found more than once: as a file, and for each place that starts it.
    .PARAMETER ConfigPath
        Configuration file, see Config\VbsMigration.config.example.psd1.
    .PARAMETER Path
        One or more folders to search on this computer.
    .EXAMPLE
        Find-VbsUsage -ConfigPath .\Config\VbsMigration.config.psd1
    .EXAMPLE
        Find-VbsUsage -Path C:\Scripts
    #>
    [CmdletBinding(DefaultParameterSetName = 'Config')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Config')]
        [string]$ConfigPath,

        [Parameter(Mandatory, ParameterSetName = 'Folder')]
        [string[]]$Path
    )

    if ($PSCmdlet.ParameterSetName -eq 'Folder') {
        foreach ($folder in $Path) {
            if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
                Write-Error "Folder not found: $folder"
                continue
            }
            # In Windows PowerShell 5.1 the filter *.vbs also returns .vbsold, so check the extension too.
            Get-ChildItem -LiteralPath $folder -Filter '*.vbs' -File -Recurse | Where-Object Extension -EQ '.vbs' | ForEach-Object {
                [pscustomobject]@{
                    Server   = [Environment]::MachineName
                    Source   = 'Script folder'
                    Location = $_.DirectoryName
                    Path     = $_.FullName
                }
            }
        }
        return
    }

    $config            = Import-VbsConfig -Path $ConfigPath
    $script:VbsLogPath = $config.LogPath
    $sources           = $config.ScanSources

    # To add a scan source: write a Find-Vbs... function in Private and add a line here.
    $scans = [ordered]@{}
    if ($sources.Sysvol)       { $scans['SYSVOL']        = { Find-VbsInSysvol -Domain $config.Domain } }
    if ($sources.LogonScripts) { $scans['Logon scripts'] = { Find-VbsLogonScript -Domain $config.Domain } }
    if ($sources.Folders -or $sources.ScheduledTasks) {
        $scans['Servers'] = {
            Find-VbsOnServer -ComputerName $config.Servers -Folder $sources.Folders -ScheduledTasks:$sources.ScheduledTasks `
                -ThrottleLimit $config.ThrottleLimit
        }
    }

    foreach ($name in $scans.Keys) {
        Write-Progress -Activity 'Searching for VBScript' -Status $name
        try {
            $found = @(& $scans[$name])
            Write-VbsLog -Message "${name}: $($found.Count) finding(s)"
            $found
        }
        catch {
            Write-VbsLog -Level ERROR -Message "${name}: $_"
            Write-Error "Searching $name failed: $_"
        }
    }
    Write-Progress -Activity 'Searching for VBScript' -Completed
}
