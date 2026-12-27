# Pester shares variables between BeforeAll and It blocks, which PSScriptAnalyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Variables are used in other Pester blocks')]
param()

# There is no domain in GitHub Actions, so the commands that need one are replaced (mocked).
BeforeAll {
    $repoRoot = Split-Path -Path $PSScriptRoot -Parent
    $samples  = Join-Path -Path $repoRoot -ChildPath 'lab/samples'
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'VbsMigration.psd1') -Force

    # Pester can only mock a command that exists, and these need RSAT or Windows.
    function global:Get-GPO { }
    function global:Get-GPOReport { }
    function global:Get-ADUser { }
    function global:Get-ScheduledTask { }
}

AfterAll {
    'Get-GPO', 'Get-GPOReport', 'Get-ADUser', 'Get-ScheduledTask' | ForEach-Object { Remove-Item -Path "function:global:$_" }
    Remove-Module -Name VbsMigration     # also forgets the log folder
}

Describe 'ConvertTo-VbsFinding' {
    It 'finds the script in: <Command>' -ForEach @(
        @{ Command = 'cscript.exe //B //NoLogo C:\Scripts\a.vbs';       Path = '\\SRV01\C$\Scripts\a.vbs' }
        @{ Command = 'wscript.exe "D:\Old scripts\a.vbs" /silent';      Path = '\\SRV01\D$\Old scripts\a.vbs' }
        @{ Command = '"C:\Windows\cscript.exe" "C:\My scripts\a.vbs"';  Path = '\\SRV01\C$\My scripts\a.vbs' }
        @{ Command = '\\FS01\Scripts\a.vbs';                            Path = '\\FS01\Scripts\a.vbs' }
        @{ Command = 'MapDrives.vbs ';                                  Path = 'MapDrives.vbs' }
    ) {
        InModuleScope VbsMigration -Parameters @{ Command = $Command } {
            param($Command)
            (ConvertTo-VbsFinding -Server SRV01 -Source Test -Command $Command).Path
        } | Should -Be $Path
    }

    It 'returns nothing for a command without a script' {
        InModuleScope VbsMigration { ConvertTo-VbsFinding -Server SRV01 -Source Test -Command 'notepad.exe' } | Should -BeNullOrEmpty
    }
}

Describe 'Find-VbsOnServer' {
    BeforeAll {
        # Runs the scan block on this computer and adds the server name, as Invoke-Command does. SRV02 doesn't answer.
        Mock -ModuleName VbsMigration Invoke-Command {
            foreach ($name in $ComputerName | Where-Object { $_ -ne 'SRV02' }) {
                & $ScriptBlock @ArgumentList | Add-Member -NotePropertyName PSComputerName -NotePropertyValue $name -PassThru
            }
        }
        Mock -ModuleName VbsMigration Get-ScheduledTask {
            [pscustomobject]@{
                TaskPath = '\Lab\'; TaskName = 'Legacy Cleanup'
                Actions  = @([pscustomobject]@{ Execute = 'cscript.exe'; Arguments = '//B C:\Scripts\CleanupTemp.vbs' })
            }
            [pscustomobject]@{
                TaskPath = '\Microsoft\Windows\PLA\'; TaskName = 'CleanupOldPerfLogs'
                Actions  = @([pscustomobject]@{ Execute = 'cscript.exe'; Arguments = 'C:\Windows\old.vbs' })
            }
            [pscustomobject]@{
                TaskPath = '\'; TaskName = 'Backup'
                Actions  = @([pscustomobject]@{ Execute = 'robocopy.exe'; Arguments = 'C:\A D:\A' })
            }
        }
        $found = InModuleScope VbsMigration -Parameters @{ Folder = $samples } {
            param($Folder)
            Find-VbsOnServer -ComputerName @('SRV01') -Folder $Folder, 'C:\DoesNotExist' -ScheduledTasks
        }
    }

    It 'finds the scripts in the folder' {
        @($found | Where-Object Source -EQ 'Script folder') | Should -HaveCount 5
    }

    It 'finds a batch file that starts a script' {
        $reference = $found | Where-Object Source -EQ 'Reference in a file'
        $reference.Path     | Should -BeLike '*run-legacy.cmd'
        $reference.Location | Should -BeLike 'cscript.exe*Inventory.vbs'
    }

    It 'finds the tasks that start a script and labels the ones from Windows' {
        $tasks = @($found | Where-Object Source -Like 'Scheduled task*')
        $tasks | Should -HaveCount 2
        $tasks[0].Path   | Should -Be '\\SRV01\C$\Scripts\CleanupTemp.vbs'
        $tasks[1].Source | Should -Be 'Scheduled task (Windows)'
    }

    It 'ignores a file with an extension that only starts with .vbs or .cmd' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'extensions')
        'a.vbs', 'b.vbsold', 'c.cmdold' | ForEach-Object { Set-Content -LiteralPath (Join-Path $folder $_) -Value 'a.vbs' }
        $found = InModuleScope VbsMigration -Parameters @{ Folder = $folder.FullName } {
            param($Folder)
            Find-VbsOnServer -ComputerName @('SRV01') -Folder $Folder
        }
        $found.Path | Should -BeLike '*a.vbs'
    }

    It 'reports an unreachable server and still scans the others' {
        $found = InModuleScope VbsMigration -Parameters @{ Folder = $samples } {
            param($Folder)
            Find-VbsOnServer -ComputerName SRV02, SRV01 -Folder $Folder -ErrorAction SilentlyContinue -ErrorVariable failed
            $script:testErrors = $failed
        }
        $found.Server | Select-Object -Unique | Should -Be 'SRV01'
        InModuleScope VbsMigration { "$script:testErrors" } | Should -BeLike '*SRV02 could not be scanned*'
    }
}

Describe 'Find-VbsInSysvol and Find-VbsLogonScript' {
    BeforeAll {
        $sysvol = Join-Path $TestDrive 'sysvol'
        $gpoId  = '11111111-2222-3333-4444-555555555555'
        $logon  = Join-Path $sysvol "Policies/{$gpoId}/User/Scripts/Logon"
        $null   = New-Item -ItemType Directory -Path $logon, (Join-Path $sysvol 'scripts')
        Copy-Item -Path (Join-Path $samples 'MapDrives.vbs') -Destination $logon
        Copy-Item -Path (Join-Path $samples 'NetlogonLogon.vbs') -Destination (Join-Path $sysvol 'scripts')

        Mock -ModuleName VbsMigration Get-GPO { [pscustomobject]@{ Id = '11111111-2222-3333-4444-555555555555'; DisplayName = 'Drives' } }
        Mock -ModuleName VbsMigration Get-GPOReport {
            '<GPO xmlns="urn:a"><User><q1:Script xmlns:q1="urn:b"><q1:Command>MapDrives.vbs</q1:Command><q1:Type>Logon</q1:Type></q1:Script></User></GPO>'
        }
        Mock -ModuleName VbsMigration Get-ADUser {
            'anna', 'bart' | ForEach-Object { [pscustomobject]@{ SamAccountName = $_; scriptPath = 'NetlogonLogon.vbs' } }
        }
    }

    It 'finds the files in SYSVOL' {
        $found = InModuleScope VbsMigration -Parameters @{ Sysvol = $sysvol } {
            param($Sysvol)
            Find-VbsInSysvol -Domain lab.local -SysvolPath $Sysvol
        }
        $found | Should -HaveCount 2
    }

    It 'finds the logon scripts of a GPO and of users, with the full path' {
        $found = InModuleScope VbsMigration -Parameters @{ Sysvol = $sysvol } {
            param($Sysvol)
            Find-VbsLogonScript -Domain lab.local -SysvolPath $Sysvol
        }
        $found.Source   | Should -Be @('GPO Logon script', 'User logon script')
        $found.Location | Should -Be @('GPO ''Drives''', '2 user(s): anna, bart')
        $found[0].Path  | Should -Exist
        # The test folder is on C:, so this path becomes \\lab.local\C$\... The real SYSVOL path is already a network path.
        $found[1].Path  | Should -BeLike '*sysvol?scripts?NetlogonLogon.vbs'
    }
}

Describe 'Find-VbsUsage with a configuration file' {
    BeforeAll {
        $logs   = Join-Path $TestDrive 'logs'
        $config = Join-Path $TestDrive 'config.psd1'
        Set-Content -LiteralPath $config -Value @"
@{
    Domain      = 'lab.local'
    Servers     = @('SRV01')
    ThrottleLimit = 5
    ScanSources = @{ Sysvol = `$true; LogonScripts = `$false; ScheduledTasks = `$false; Folders = @('C:\Scripts') }
    OutputPath  = '$TestDrive'
    LogPath     = '$logs'
}
"@
        Mock -ModuleName VbsMigration Find-VbsInSysvol { throw 'SYSVOL is offline' }
        Mock -ModuleName VbsMigration Find-VbsLogonScript { }
        Mock -ModuleName VbsMigration Find-VbsOnServer { [pscustomobject]@{ Server = 'SRV01'; Path = 'a.vbs' } }
        $found = Find-VbsUsage -ConfigPath $config -ErrorAction SilentlyContinue -ErrorVariable failed
    }

    It 'continues when one source fails, and reports it' {
        $found.Server | Should -Be 'SRV01'
        "$failed"     | Should -BeLike '*SYSVOL is offline*'
    }

    It 'skips a source that is switched off' {
        Should -Invoke -ModuleName VbsMigration Find-VbsLogonScript -Times 0 -Scope Describe
    }

    It 'scans as many servers at the same time as the configuration file says' {
        Should -Invoke -ModuleName VbsMigration Find-VbsOnServer -Times 1 -Exactly -Scope Describe -ParameterFilter { $ThrottleLimit -eq 5 }
    }

    It 'writes the result and the problem to the log' {
        $log = Get-Content -Path (Join-Path $logs '*.log') -Raw
        $log | Should -BeLike '*`[ERROR`] SYSVOL: SYSVOL is offline*'
        $log | Should -BeLike '*Servers: 1 finding(s)*'
    }

    It 'refuses a configuration file with a missing setting' {
        $incomplete = Join-Path $TestDrive 'incomplete.psd1'
        Set-Content -LiteralPath $incomplete -Value "@{ Servers = @('SRV01') }"
        { Find-VbsUsage -ConfigPath $incomplete } | Should -Throw "*'Domain' is missing*"
    }
}
