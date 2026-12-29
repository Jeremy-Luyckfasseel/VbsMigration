# Pester shares variables between BeforeAll and It blocks, which PSScriptAnalyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Variables are used in other Pester blocks')]
param()

BeforeAll {
    $repoRoot = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'VbsMigration.psd1') -Force
}

Describe 'Compare-VbsScript: the result' {
    BeforeAll {
        # These tests run nothing: Invoke-VbsTestRun is replaced, so the session is never used.
        $session = New-MockObject -Type System.Management.Automation.Runspaces.PSSession -Properties @{ ComputerName = 'TESTVM' }
        $new     = Join-Path $TestDrive 'new.ps1'
        Set-Content -LiteralPath $new -Value '# converted'
        $common  = @{ Path = 'old.vbs'; ConvertedPath = $new; Session = $session; Folder = 'C:\Test'; Confirm = $false }
    }

    It 'is <Expected> when <Name>' -ForEach @(
        @{ Name = 'both made the same change';      Expected = 'Same';      Old = 'a', 'b'; New = 'b', 'a'; OldError = '';  NewError = '' }
        @{ Name = 'one change is missing';          Expected = 'Different'; Old = 'a', 'b'; New = @('a');   OldError = '';  NewError = '' }
        @{ Name = 'both removed the only file';     Expected = 'Same';      Old = @();      New = @();      OldError = '';  NewError = '' }
        @{ Name = 'nothing changed';                Expected = 'NoEffect';  Old = @('a');   New = @('a');   OldError = '';  NewError = '' }
        @{ Name = 'both failed without a change';   Expected = 'NoEffect';  Old = @('a');   New = @('a');   OldError = 'x'; NewError = 'y' }
        @{ Name = 'only the new script failed';     Expected = 'Different'; Old = 'a', 'b'; New = 'a', 'b'; OldError = '';  NewError = 'y' }
    ) {
        $run = [pscustomobject]@{ Before = @('a'); Old = $Old; OldError = $OldError; New = $New; NewError = $NewError }
        Mock -ModuleName VbsMigration Invoke-VbsTestRun { $run }.GetNewClosure()
        (Compare-VbsScript @common).Result | Should -Be $Expected
    }

    It 'tells which script made a change that the other one did not' {
        $run = [pscustomobject]@{ Before = @(); Old = @('File C:\Test\a'); OldError = ''; New = @('File C:\Test\b'); NewError = '' }
        Mock -ModuleName VbsMigration Invoke-VbsTestRun { $run }.GetNewClosure()
        $result = Compare-VbsScript @common
        $result.Changes     | Should -Be '=> File C:\Test\a'
        $result.Differences | Should -BeLike '*only after the old script: File C:\Test\a*'
        $result.Differences | Should -BeLike '*only after the new script: File C:\Test\b*'
    }

    It 'warns when a script uses the registry, because that is not compared' {
        Set-Content -LiteralPath $new -Value 'Remove-ItemProperty -LiteralPath ''HKCU:\Software\App'' -Name ''x'''
        Mock -ModuleName VbsMigration Invoke-VbsTestRun { [pscustomobject]@{ Before = @(); Old = @(); OldError = ''; New = @(); NewError = '' } }
        (Compare-VbsScript @common).Warning | Should -BeLike '*registry*'
    }

    It 'reports a failed comparison and continues with the next script' {
        Mock -ModuleName VbsMigration Invoke-VbsTestRun { throw 'no connection' }
        $rows    = 1..2 | ForEach-Object { [pscustomobject]@{ Path = "$_.vbs"; OutputFile = $new } }
        $results = $rows | Compare-VbsScript -Session $session -Folder 'C:\Test' -Confirm:$false -ErrorAction SilentlyContinue
        $results.Result     | Should -Be @('Failed', 'Failed')
        $results[0].Warning | Should -BeLike '*no connection*'
    }

    It 'runs nothing with -WhatIf' {
        Mock -ModuleName VbsMigration Invoke-VbsTestRun { }
        Compare-VbsScript @common -WhatIf | Should -BeNullOrEmpty
        Should -Not -Invoke -ModuleName VbsMigration Invoke-VbsTestRun
    }

    It 'refuses <_> as a folder' -ForEach 'C:\', 'C:', 'C:\Scripts\', 'Scripts' {
        $common.Folder = $_
        { Compare-VbsScript @common } | Should -Throw '*Folder*'
        $common.Folder = 'C:\Test'
    }
}

# Only on GitHub Actions: the scripts really run, and PowerShell Remoting is turned on for it.
# The computer connects to itself, so it stands in for the test VM.
Describe 'Compare-VbsScript: with real scripts' -Skip:(-not $env:GITHUB_ACTIONS) {
    BeforeAll {
        $null    = Enable-PSRemoting -Force -SkipNetworkProfileCheck -WarningAction SilentlyContinue
        $session = New-PSSession -ComputerName localhost -ErrorAction Stop
        $folder  = 'C:\VbsCompareTest'
        $output  = Join-Path $TestDrive 'output'
        $vbs     = Join-Path $TestDrive 'test.vbs'

        # Converts the VBScript lines and compares both versions. -Replace changes the converted script first.
        function Test-Script ([string[]]$Line, [string[]]$Replace) {
            Set-Content -LiteralPath $vbs -Value (@('Set f = CreateObject("Scripting.FileSystemObject")') + $Line)
            $converted = Convert-VbsScript -Path $vbs -OutputPath $output -Force
            $converted.Status | Should -Be 'FullyConverted'
            if ($Replace) {
                $code = (Get-Content -LiteralPath $converted.OutputFile -Raw).Replace($Replace[0], $Replace[1])
                Set-Content -LiteralPath $converted.OutputFile -Value $code
            }
            $converted | Compare-VbsScript -Session $session -Folder $folder -Confirm:$false
        }
    }

    AfterAll {
        Remove-PSSession -Session $session
        Remove-Item -LiteralPath $folder -Recurse -ErrorAction SilentlyContinue
    }

    BeforeEach {
        Remove-Item -LiteralPath $folder -Recurse -ErrorAction SilentlyContinue
        $null = New-Item -ItemType Directory -Path "$folder\Sub"
        Set-Content -LiteralPath "$folder\app.ini" -Value '[app]'
        Set-Content -LiteralPath "$folder\old.log" -Value 'log'
    }

    It 'gives Same for a script that copies, creates and deletes, and puts the folder back' {
        $result = Test-Script -Line @(
            "f.CopyFile ""$folder\app.ini"", ""$folder\Sub\app.ini"""
            "f.CreateFolder ""$folder\New"""
            "f.DeleteFile ""$folder\old.log"""
        )
        $result.Result  | Should -Be 'Same' -Because ($result | Out-String)
        $result.Changes | Should -BeLike "*=> Folder $folder\New*"
        (Get-ChildItem -LiteralPath $folder -Recurse).Name | Sort-Object | Should -Be @('app.ini', 'old.log', 'Sub')
        Get-Item -Path 'C:\VbsCompare-*' | Should -BeNullOrEmpty
    }

    It 'gives Different when the new script makes another folder' {
        $result = Test-Script -Line "f.CreateFolder ""$folder\New""" -Replace "$folder\New", "$folder\Wrong"
        $result.Result      | Should -Be 'Different' -Because ($result | Out-String)
        $result.Differences | Should -BeLike "*only after the new script: Folder $folder\Wrong*"
    }

    It 'gives Different when only the old script gives an error' {
        $result = Test-Script -Line "f.CreateFolder ""$folder\Sub""" -Replace "New-Item", "# New-Item"
        $result.Result   | Should -Be 'Different' -Because ($result | Out-String)
        $result.OldError | Should -Not -BeNullOrEmpty
        $result.NewError | Should -BeNullOrEmpty
    }

    It 'gives NoEffect when both scripts give the same error' {
        $result = Test-Script -Line "f.CreateFolder ""$folder\Sub"""
        $result.Result   | Should -Be 'NoEffect' -Because ($result | Out-String)
        $result.OldError | Should -Not -BeNullOrEmpty
        $result.NewError | Should -Not -BeNullOrEmpty
    }

    Context 'network drives' {
        BeforeAll { $line = 'Set n = CreateObject("WScript.Network")', 'n.MapNetworkDrive "Y:", "\\localhost\C$"' }

        AfterEach {
            Invoke-Command -Session $session { (Test-Path -LiteralPath 'Y:\'), (Test-Path -LiteralPath 'HKCU:\Network\Y') } |
                Should -Be @($false, $false) -Because 'the drive must be removed after the comparison'
        }

        It 'gives Same for a network drive' {
            $result = Test-Script -Line $line
            $result.Result  | Should -Be 'Same' -Because ($result | Out-String)
            $result.Changes | Should -Be '=> Drive Y: \\localhost\C$'
        }

        It 'gives Different when only the new script makes Windows remember the drive' {
            $result = Test-Script -Line $line -Replace 'HKCU:\Network\Y', 'HKCU:\Network\Z'
            $result.Result      | Should -Be 'Different' -Because ($result | Out-String)
            $result.Differences | Should -BeLike '*only after the new script: Drive Y: \\localhost\C$ (remembered)*'
        }
    }
}
