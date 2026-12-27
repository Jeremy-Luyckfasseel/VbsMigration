# Pester shares variables between BeforeAll and It blocks, which PSScriptAnalyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Variables are used in other Pester blocks')]
param()

BeforeAll {
    $repoRoot = Split-Path -Path $PSScriptRoot -Parent
    $samples  = Join-Path -Path $repoRoot -ChildPath 'lab/samples'
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'VbsMigration.psd1') -Force
}

Describe 'Find-VbsUsage' {
    It 'finds the five sample scripts and nothing else' {
        (Find-VbsUsage -Path $samples).Path | Split-Path -Leaf | Sort-Object |
            Should -Be @('CleanupTemp.vbs', 'CopyDefaults.vbs', 'Inventory.vbs', 'MapDrives.vbs', 'NetlogonLogon.vbs')
    }

    It 'ignores a file with an extension that only starts with .vbs' {
        # In Windows PowerShell 5.1 the filter *.vbs also returns these.
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'extensions')
        $null   = New-Item -ItemType File -Path (Join-Path $folder 'a.vbs'), (Join-Path $folder 'b.vbsold')
        (Find-VbsUsage -Path $folder).Path | Split-Path -Leaf | Should -Be 'a.vbs'
    }

    It 'reports a missing folder and continues with the next one' {
        $found = Find-VbsUsage -Path 'TestDrive:\missing', $samples -ErrorAction SilentlyContinue -ErrorVariable problems
        $found | Should -HaveCount 5
        $problems[0] | Should -BeLike '*Folder not found*'
    }
}

Describe 'Invoke-VbsMigration' {
    BeforeAll {
        $output = Join-Path $TestDrive 'full'
        $config = Join-Path $TestDrive 'config.psd1'
        Set-Content -LiteralPath $config -Value @"
@{
    Domain      = 'lab.local'
    Servers     = @('SRV01')
    ScanSources = @{ Folders = @('C:\Scripts') }
    OutputPath  = '$output'
    LogPath     = '$(Join-Path $TestDrive 'logs')'
}
"@
        # The samples stand in for the servers. MapDrives.vbs is found in two places.
        $found  = @(Find-VbsUsage -Path $samples)
        $found += $found | Where-Object Path -Like '*MapDrives.vbs'
        Mock -ModuleName VbsMigration Find-VbsOnServer { $found }.GetNewClosure()
    }

    AfterAll {
        Remove-Module -Name VbsMigration     # also forgets the log folder
        Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'VbsMigration.psd1') -Force
    }

    It 'writes nothing but the log with -WhatIf' {
        $summary = Invoke-VbsMigration -ConfigPath $config -WhatIf
        $summary.Files | Should -Be 5
        $output        | Should -Not -Exist
        Join-Path $TestDrive 'logs' | Should -Exist
    }

    It 'does the whole run and counts every script once' {
        $summary = Invoke-VbsMigration -ConfigPath $config
        $summary.Places         | Should -Be 6
        $summary.Files          | Should -Be 5
        $summary.FullyConverted | Should -Be 2
        $summary.ReviewNeeded   | Should -Be 2
        $summary.NotConvertible | Should -Be 1
        $summary.Failed         | Should -Be 0
        $summary.ReadinessScore | Should -Be 40
        $summary.Report         | Should -Exist
    }

    It 'converts only the scripts that were chosen with -Select' {
        # The mock runs once for every row, and "chooses" the rows with MapDrives.vbs.
        Mock -ModuleName VbsMigration Out-GridView { $InputObject | Where-Object Path -Like '*MapDrives.vbs' }
        $summary = Invoke-VbsMigration -ConfigPath $config -Select -Force
        $summary.Places | Should -Be 2
        $summary.Files  | Should -Be 1
        (Import-Csv -LiteralPath (Join-Path $output 'report.csv')).Path | Should -BeLike '*MapDrives.vbs'
    }

    It 'converts nothing when the window is cancelled' {
        Mock -ModuleName VbsMigration Out-GridView { }
        Mock -ModuleName VbsMigration Convert-VbsFile { }
        $summary = Invoke-VbsMigration -ConfigPath $config -Select -WarningAction SilentlyContinue
        $summary.Files | Should -Be 0
        Should -Not -Invoke -ModuleName VbsMigration Convert-VbsFile
    }
}

Describe 'Find, convert, check and report' {
    It 'puts every found script in the CSV and HTML report' {
        Find-VbsUsage -Path $samples |
            Convert-VbsScript -OutputPath 'TestDrive:\out' |
            New-VbsMigrationReport -OutputPath 'TestDrive:\out'

        $rows = Import-Csv -LiteralPath 'TestDrive:\out\report.csv'
        $rows | Should -HaveCount 5
        ($rows | Where-Object Path -Like '*MapDrives.vbs').Status | Should -Be 'FullyConverted'
        'TestDrive:\out\report.html' | Should -FileContentMatch 'MapDrives.vbs'
        'TestDrive:\out\report.html' | Should -FileContentMatch 'Readiness score: 40%'
    }
}

Describe 'Get-VbsReadiness' {
    It 'returns <Expected> for <Name>' -ForEach @(
        @{ Name = 'one of three scripts, rounded down'; Expected = 33;    Status = 'FullyConverted', 'ReviewNeeded', 'Reference' }
        @{ Name = 'every script converted';             Expected = 100;   Status = 'FullyConverted', 'FullyConverted' }
        @{ Name = 'no scripts';                         Expected = $null; Status = @() }
    ) {
        $number  = 0
        $results = @($Status | ForEach-Object { [pscustomobject]@{ Source = 'Script folder'; Path = "C:\$((++$number)).vbs"; Status = $_ } })
        InModuleScope VbsMigration -Parameters @{ Results = $results } {
            param($Results)
            Get-VbsReadiness -Result $Results
        } | Should -Be $Expected
    }

    It 'counts a script once and ignores the tasks from Windows itself' {
        $results = @(
            [pscustomobject]@{ Source = 'Script folder';            Path = 'C:\a.vbs'; Status = 'FullyConverted' }
            [pscustomobject]@{ Source = 'Scheduled task';           Path = 'C:\a.vbs'; Status = 'FullyConverted' }
            [pscustomobject]@{ Source = 'Script folder';            Path = 'C:\b.vbs'; Status = 'NotConvertible' }
            [pscustomobject]@{ Source = 'Scheduled task (Windows)'; Path = 'C:\w.vbs'; Status = 'NotConvertible' }
        )
        InModuleScope VbsMigration -Parameters @{ Results = $results } {
            param($Results)
            Get-VbsReadiness -Result $Results
        } | Should -Be 50
    }
}
