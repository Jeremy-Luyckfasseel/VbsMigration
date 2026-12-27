# Example configuration for the test lab. Copy this file to VbsMigration.config.psd1 and adjust it.
@{
    # DNS name of the Active Directory domain, used to find SYSVOL.
    Domain      = 'lab.local'

    # Servers to scan in parallel with PowerShell Remoting.
    Servers     = @('DC01', 'SRV01')

    # How many servers are scanned at the same time. A server that is switched off keeps its place for about 20 seconds.
    ThrottleLimit = 64

    # Where to look for VBScript.
    ScanSources = @{
        Sysvol         = $true                       # files in SYSVOL and NETLOGON
        LogonScripts   = $true                       # scripts set in a GPO or on a user account
        ScheduledTasks = $true                       # tasks that start a .vbs file, on every server
        Folders        = @('C:\Scripts')             # folders to search on every server
    }

    # Where reports, converted scripts and logs are written.
    OutputPath  = 'C:\VbsMigration\Output'
    LogPath     = 'C:\VbsMigration\Logs'
}
