# Example configuration. Copy this file to VbsMigration.config.psd1 and adjust it.
@{
    # Servers to scan in parallel with PowerShell Remoting.
    Servers     = @('DC01', 'SRV01')

    # Where to look for VBScript.
    ScanSources = @{
        Sysvol         = $true                       # GPO logon/logoff scripts and NETLOGON
        ScheduledTasks = $true                       # tasks that start wscript/cscript or a .vbs file
        Folders        = @('C:\Scripts')             # extra folders to search on every server
    }

    # Where reports, converted scripts and logs are written.
    OutputPath  = 'C:\VbsMigration\Output'
    LogPath     = 'C:\VbsMigration\Logs'
}
