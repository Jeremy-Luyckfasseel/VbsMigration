# Pester shares variables between BeforeAll and It blocks, which PSScriptAnalyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Variables are used in other Pester blocks')]
param()

BeforeAll {
    $repoRoot = Split-Path -Path $PSScriptRoot -Parent
    $samples  = Join-Path -Path $repoRoot -ChildPath 'lab/samples'
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'VbsMigration.psd1') -Force
}

Describe 'Convert-VbsLine: supported lines' {
    It '<Name>' -ForEach @(
        @{ Name = 'comment'
           Vbs = "' maps the drives"
           Expected = '# maps the drives' }
        @{ Name = 'Dim'
           Vbs = 'Dim objNetwork, objFSO'
           Expected = '' }
        @{ Name = 'CreateObject'
           Vbs = 'Set objFSO = CreateObject("Scripting.FileSystemObject")'
           Expected = '' }
        @{ Name = 'MapNetworkDrive'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\Shared"'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\Shared'' -Persist -Scope Global; if ($?) { Remove-Item -LiteralPath ''HKCU:\Network\S'' -ErrorAction Ignore }' }
        @{ Name = 'RemoveNetworkDrive'
           Vbs = 'objNetwork.RemoveNetworkDrive "P:"'
           Expected = 'Remove-SmbMapping -LocalPath ''P:'' -Force' }
        @{ Name = 'lower case, other spacing and a joined value'
           Vbs = '  net.mapnetworkdrive   "S:"  ,"\\SRV01\"&net.computername'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root (''\\SRV01\'' + $env:COMPUTERNAME) -Persist -Scope Global; if ($?) { Remove-Item -LiteralPath ''HKCU:\Network\S'' -ErrorAction Ignore }' }
        @{ Name = 'CreateFolder with a comment behind it'
           Vbs = 'objFSO.CreateFolder "C:\Data" '' the "data" folder'
           Expected = 'New-Item -ItemType Directory -Path ''C:\Data''' }
        @{ Name = 'apostrophe and $ inside text'
           Vbs = 'objFSO.CreateFolder "C:\Jan''s $files"'
           Expected = 'New-Item -ItemType Directory -Path ''C:\Jan''''s $files''' }
        @{ Name = 'If Not ... Then on one line'
           Vbs = 'If Not objFSO.FolderExists("H:\Data") Then objFSO.CreateFolder "H:\Data"'
           Expected = 'if (-not (Test-Path -LiteralPath ''H:\Data'' -PathType Container)) { New-Item -ItemType Directory -Path ''H:\Data'' }' }
        @{ Name = 'If that compares the computer name'
           Vbs = 'If objNetwork.ComputerName = "SRV01" Then objFSO.CreateFolder "C:\Data"'
           Expected = 'if ($env:COMPUTERNAME -ceq ''SRV01'') { New-Item -ItemType Directory -Path ''C:\Data'' }' }
        @{ Name = 'If with <> and Not'
           Vbs = 'If Not n.UserDomain <> "LAB" Then f.CreateFolder "C:\Data"'
           Expected = 'if (-not ($env:USERDOMAIN -cne ''LAB'')) { New-Item -ItemType Directory -Path ''C:\Data'' }' }
        @{ Name = 'CopyFile with a joined value'
           Vbs = 'objFSO.CopyFile "C:\app.ini", "C:\app-" & objNetwork.ComputerName & ".ini"'
           Expected = 'Copy-Item -Path ''C:\app.ini'' -Destination (''C:\app-'' + $env:COMPUTERNAME + ''.ini'')' }
        @{ Name = 'On Error Resume Next'
           Vbs = 'On Error Resume Next'
           Expected = '$ErrorActionPreference = ''SilentlyContinue''; $Error.Clear()' }
        @{ Name = 'On Error GoTo 0'
           Vbs = 'On Error GoTo 0'
           Expected = '$ErrorActionPreference = ''Stop''; $Error.Clear()' }
        @{ Name = 'check on Err.Number'
           Vbs = 'If Err.Number <> 0 Then f.CreateFolder "C:\Data"'
           Expected = 'if ($Error.Count -gt 0) { New-Item -ItemType Directory -Path ''C:\Data'' }' }
        @{ Name = 'check on Err without .Number'
           Vbs = 'If Err = 0 Then Err.Clear'
           Expected = 'if ($Error.Count -eq 0) { $Error.Clear() }' }
        @{ Name = 'RegWrite with text'
           Vbs = 's.RegWrite "HKCU\Software\App\User", n.UserName'
           Expected = 'if (-not (Test-Path -LiteralPath ''HKCU:\Software\App'')) { $null = New-Item -Path ''HKCU:\Software\App'' -Force }; $null = New-ItemProperty -LiteralPath ''HKCU:\Software\App'' -Name ''User'' -Value $env:USERNAME -PropertyType String -Force' }
        @{ Name = 'RegWrite with a number'
           Vbs = 's.RegWrite "HKLM\SOFTWARE\App\Count", 1, "REG_DWORD"'
           Expected = 'if (-not (Test-Path -LiteralPath ''HKLM:\SOFTWARE\App'')) { $null = New-Item -Path ''HKLM:\SOFTWARE\App'' -Force }; $null = New-ItemProperty -LiteralPath ''HKLM:\SOFTWARE\App'' -Name ''Count'' -Value 1 -PropertyType DWord -Force' }
        @{ Name = 'RegRead'
           Vbs = 'strUser = s.RegRead("HKCU\Software\App\User")'
           Expected = '$strUser = [string](Get-ItemPropertyValue -LiteralPath ''HKCU:\Software\App'' -Name ''User'')' }
        @{ Name = 'RegDelete'
           Vbs = 's.RegDelete "HKCU\Software\App\User"'
           Expected = 'Remove-ItemProperty -LiteralPath ''HKCU:\Software\App'' -Name ''User''' }
        @{ Name = 'environment variable'
           Vbs = 'f.CreateFolder s.ExpandEnvironmentStrings("%APPDATA%") & "\App"'
           Expected = 'New-Item -ItemType Directory -Path ([Environment]::ExpandEnvironmentVariables(''%APPDATA%'') + ''\App'')' }
        @{ Name = 'environment variable as the whole argument'
           Vbs = 'f.CreateFolder s.ExpandEnvironmentStrings("%APPDATA%\App")'
           Expected = 'New-Item -ItemType Directory -Path ([Environment]::ExpandEnvironmentVariables(''%APPDATA%\App''))' }
        @{ Name = 'DeleteFile'
           Vbs = 'f.DeleteFile "C:\Temp\*.tmp"'
           Expected = 'Get-Item -Path ''C:\Temp\*.tmp'' | Where-Object { -not $_.PSIsContainer } | Remove-Item' }
        @{ Name = 'DeleteFile, also read-only files'
           Vbs = 'f.DeleteFile "C:\Temp\a.tmp", True'
           Expected = 'Get-Item -Path ''C:\Temp\a.tmp'' | Where-Object { -not $_.PSIsContainer } | Remove-Item -Force' }
        @{ Name = 'AddWindowsPrinterConnection'
           Vbs = 'n.AddWindowsPrinterConnection "\\SRV01\Printer1"'
           Expected = 'Add-Printer -ConnectionName ''\\SRV01\Printer1''' }
        @{ Name = 'RemovePrinterConnection'
           Vbs = 'n.RemovePrinterConnection "\\SRV01\Printer1"'
           Expected = 'Remove-Printer -Name ''\\SRV01\Printer1''' }
    ) {
        InModuleScope VbsMigration -Parameters @{ Vbs = $Vbs } {
            param($Vbs)
            (Convert-VbsLine -Line $Vbs).Text
        } | Should -BeExactly $Expected
    }
}

Describe 'Convert-VbsLine: lines that must go to review' {
    It '<Name>' -ForEach @(
        @{ Name = 'extra arguments';              Vbs = 'n.MapNetworkDrive "S:", "\\SRV01\Shared", False, "user", "pw"' }
        @{ Name = 'removing a drive by force';    Vbs = 'n.RemoveNetworkDrive "P:", True' }
        @{ Name = 'function call in the path';    Vbs = 'n.MapNetworkDrive "S:", "\\SRV01\" & UCase(strName)' }
        @{ Name = 'unknown name in the path';     Vbs = 'n.MapNetworkDrive "S:", "\\SRV01\" & Date' }
        @{ Name = 'two statements on one line';   Vbs = 'f.CreateFolder "C:\A" : f.CreateFolder "C:\B"' }
        @{ Name = 'If with Else on one line';     Vbs = 'If f.FolderExists("C:\A") Then f.CreateFolder "C:\B" Else f.CreateFolder "C:\C"' }
        @{ Name = 'If with an unknown statement'; Vbs = 'If f.FolderExists("C:\A") Then f.DeleteFolder "C:\A"' }
        @{ Name = 'start of an If block';         Vbs = 'If f.FolderExists("C:\A") Then '' check first' }
        @{ Name = 'If with And';                  Vbs = 'If f.FileExists("C:\A") And f.FileExists("C:\B") Then f.CreateFolder "C:\C"' }
        @{ Name = 'CopyFile without overwriting'; Vbs = 'f.CopyFile "C:\A", "C:\B", False' }
        @{ Name = 'check on one error number';    Vbs = 'If Err.Number = 70 Then f.CreateFolder "C:\A"' }
        @{ Name = 'RegWrite with a function';     Vbs = 'objShell.RegWrite "HKLM\SOFTWARE\X", Now, "REG_SZ"' }
        @{ Name = 'RegWrite of another type';     Vbs = 's.RegWrite "HKCU\Software\X", "%TEMP%", "REG_EXPAND_SZ"' }
        @{ Name = 'RegDelete of a whole key';     Vbs = 's.RegDelete "HKCU\Software\App\"' }
        @{ Name = 'DeleteFile with [ ]';          Vbs = 'f.DeleteFile "C:\Temp\file[1].txt"' }
        @{ Name = 'environment of a process';     Vbs = 'strPath = s.Environment("PROCESS")("PATH")' }
    ) {
        InModuleScope VbsMigration -Parameters @{ Vbs = $Vbs } {
            param($Vbs)
            (Convert-VbsLine -Line $Vbs).NeedsReview
        } | Should -BeTrue
    }
}

Describe 'Convert-VbsCode: blocks' {
    BeforeAll {
        # Private functions are only visible inside the module.
        function Get-Converted ([string[]]$Vbs) {
            InModuleScope VbsMigration -Parameters @{ Vbs = $Vbs } {
                param($Vbs)
                $script:VbsVariables.Clear()
                Convert-VbsCode -Line $Vbs
            }
        }
    }

    It 'converts If ... Else ... End If' {
        $results = Get-Converted 'If f.FileExists("C:\A") Then', 'f.CreateFolder "C:\B"', 'Else', 'f.CreateFolder "C:\C"', 'End If'
        $results.Text | Should -Be @(
            'if (Test-Path -LiteralPath ''C:\A'' -PathType Leaf) {'
            '    New-Item -ItemType Directory -Path ''C:\B'''
            '} else {'
            '    New-Item -ItemType Directory -Path ''C:\C'''
            '}'
        )
    }

    It 'converts variables that got a value earlier' {
        $results = Get-Converted 'strRoot = "\\SRV01\"', 'strPath = STRROOT & n.UserName', 'If strPath <> "" Then n.MapNetworkDrive "H:", strPath'
        $results.Text | Should -Be @(
            '$strRoot = ''\\SRV01\'''
            '$strPath = ($STRROOT + $env:USERNAME)'
            'if ($strPath -cne '''') { New-PSDrive -Name H -PSProvider FileSystem -Root $strPath -Persist -Scope Global; if ($?) { Remove-Item -LiteralPath ''HKCU:\Network\H'' -ErrorAction Ignore } }'
        )
    }

    It 'marks <Name>' -ForEach @(
        @{ Name = 'a variable without a value';           Vbs = 'f.CreateFolder strPath' }
        @{ Name = 'a variable that gets its value later'; Vbs = 'f.CreateFolder strPath', 'strPath = "C:\A"' }
        @{ Name = 'an unknown variable in a condition';   Vbs = 'If f.FolderExists(strPath) Then f.CreateFolder "C:\A"' }
        @{ Name = 'a built-in function as value';         Vbs = 'strToday = Date' }
        @{ Name = 'a number as value';                    Vbs = 'intCount = 5' }
    ) {
        (Get-Converted $Vbs)[0].NeedsReview | Should -BeTrue
    }

    It 'converts nested blocks and ElseIf' {
        $results = Get-Converted @(
            'If f.FileExists("C:\A") Then'
            'If f.FileExists("C:\B") Then'
            'f.CreateFolder "C:\C"'
            'Else'
            'f.CreateFolder "C:\D"'
            'End If'
            'ElseIf n.UserName = "anna" Then'
            'f.CreateFolder "C:\E"'
            'End If'
        )
        $results.Text | Should -Be @(
            'if (Test-Path -LiteralPath ''C:\A'' -PathType Leaf) {'
            '    if (Test-Path -LiteralPath ''C:\B'' -PathType Leaf) {'
            '        New-Item -ItemType Directory -Path ''C:\C'''
            '    } else {'
            '        New-Item -ItemType Directory -Path ''C:\D'''
            '    }'
            '} elseif ($env:USERNAME -ceq ''anna'') {'
            '    New-Item -ItemType Directory -Path ''C:\E'''
            '}'
        )
    }

    It 'marks only the inner block when that one is not supported' {
        $results = Get-Converted 'If f.FileExists("C:\A") Then', 'For Each x In y', 'f.CreateFolder "C:\B"', 'Next', 'f.CreateFolder "C:\C"', 'End If'
        $results.NeedsReview | Should -Be @($false, $true, $true, $true, $false, $false)
    }

    It 'marks only the unknown line inside a supported block' {
        $results = Get-Converted 'If f.FileExists("C:\A") Then', 'f.DeleteFolder "C:\A"', 'f.CreateFolder "C:\B"', 'End If'
        $results.NeedsReview | Should -Be @($false, $true, $false, $false)
    }

    # Each block contains a CreateFolder that would be converted if it stood on its own.
    It 'marks the whole block: <Name>' -ForEach @(
        @{ Name = 'ElseIf with an unknown condition'
           Vbs = 'If f.FileExists("C:\A") Then', 'f.CreateFolder "C:\B"', 'ElseIf x > 5 Then', 'f.CreateFolder "C:\D"', 'End If' }
        @{ Name = 'Else If with a space'
           Vbs = 'If f.FileExists("C:\A") Then', 'Else If f.FileExists("C:\B") Then', 'f.CreateFolder "C:\C"', 'End If', 'f.CreateFolder "C:\D"', 'End If' }
        @{ Name = 'unknown condition'
           Vbs = 'If x > 5 Then', 'f.CreateFolder "C:\A"', 'End If' }
        @{ Name = 'unknown condition with a supported block inside'
           Vbs = 'If x > 5 Then', 'If f.FileExists("C:\A") Then', 'f.CreateFolder "C:\B"', 'End If', 'End If' }
        @{ Name = 'condition over two lines'
           Vbs = 'If f.FileExists("C:\A") And _', 'f.FileExists("C:\B") Then', 'f.CreateFolder "C:\C"', 'End If' }
        @{ Name = 'loop'
           Vbs = 'For Each x In y', 'f.CreateFolder "C:\A"', 'Next' }
        @{ Name = 'procedure'
           Vbs = 'Private Sub Make(x)', 'f.CreateFolder "C:\A"', 'End Sub' }
        @{ Name = 'If without End If'
           Vbs = 'If f.FileExists("C:\A") Then', 'f.CreateFolder "C:\B"' }
    ) {
        $results = Get-Converted $Vbs
        $results | Should -HaveCount $Vbs.Count
        $results.NeedsReview | Should -Not -Contain $false
    }

    It 'continues normally after a block that went to review' {
        $results = Get-Converted 'For Each x In y', 'f.CreateFolder "C:\A"', 'Next', 'f.CreateFolder "C:\B"'
        $results.NeedsReview | Should -Be @($true, $true, $true, $false)
    }
}

Describe 'Convert-VbsScript' {
    It 'gives every lab sample the status in lab/expected-findings.csv' {
        $expected = Import-Csv -LiteralPath (Join-Path $repoRoot 'lab/expected-findings.csv') | Where-Object Script -Like '*.vbs'
        foreach ($row in $expected) {
            $result = Convert-VbsScript -Path (Join-Path $samples $row.Script) -OutputPath 'TestDrive:\status' -Force
            $result.Status | Should -Be $row.ExpectedStatus -Because "that is the answer key for $($row.Script)"
        }
    }

    It 'gives a warning for On Error Resume Next' {
        $result = Convert-VbsScript -Path (Join-Path $samples 'CopyDefaults.vbs') -OutputPath 'TestDrive:\warning'
        $result.Status  | Should -Be 'FullyConverted'
        $result.Warning | Should -BeLike 'On Error Resume Next*'
    }

    It 'sends a script to review when a variable name is reserved in PowerShell' {
        $path = Join-Path $TestDrive 'reserved.vbs'
        Set-Content -LiteralPath $path -Value 'home = "C:\Data"', 'f.CreateFolder home'
        $result = Convert-VbsScript -Path $path -OutputPath 'TestDrive:\reserved'
        $result.Status   | Should -Be 'ReviewNeeded'
        $result.Findings | Should -BeLike 'PSAvoidAssignmentToAutomaticVariable*'
    }

    It 'gives each script only its own findings when several are converted at once' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'several')
        Set-Content -LiteralPath (Join-Path $folder '1.vbs') -Value 'f.CreateFolder "C:\A"'
        Set-Content -LiteralPath (Join-Path $folder '2.vbs') -Value 'home = "C:\Data"', 'f.CreateFolder home'
        Set-Content -LiteralPath (Join-Path $folder '3.vbs') -Value 'f.CreateFolder "C:\B"'
        $results = Find-VbsUsage -Path $folder | Sort-Object -Property Path | Convert-VbsScript -OutputPath 'TestDrive:\several-out'
        $results.Status      | Should -Be @('FullyConverted', 'ReviewNeeded', 'FullyConverted')
        $results[0].Findings | Should -BeNullOrEmpty
        $results[1].Findings | Should -BeLike 'PSAvoidAssignmentToAutomaticVariable*'
        $results[2].Findings | Should -BeNullOrEmpty
    }

    It 'keeps two scripts with the same name apart' {
        foreach ($folder in 'one', 'two') {
            $null = New-Item -ItemType Directory -Path (Join-Path $TestDrive $folder)
            Set-Content -LiteralPath (Join-Path $TestDrive "$folder/same.vbs") -Value "f.CreateFolder ""C:\$folder"""
        }
        $results = Find-VbsUsage -Path $TestDrive | Where-Object Path -Like '*same.vbs' | Convert-VbsScript -OutputPath 'TestDrive:\same'
        $results.Status | Should -Be @('FullyConverted', 'FullyConverted')
        $results[0].OutputFile | Should -Not -Be $results[1].OutputFile
    }

    It 'converts a script once when it was found in two places' {
        $path  = Join-Path $samples 'MapDrives.vbs'
        $found = 'GPO', 'SYSVOL' | ForEach-Object { [pscustomobject]@{ Server = 'lab.local'; Source = $_; Location = ''; Path = $path } }
        $results = $found | Convert-VbsScript -OutputPath 'TestDrive:\places' -ErrorAction Stop
        $results.Source | Should -Be @('GPO', 'SYSVOL')
        $results.Status | Should -Be @('FullyConverted', 'FullyConverted')
    }

    It 'gives a batch file the status Reference' {
        (Convert-VbsScript -Path (Join-Path $samples 'run-legacy.cmd') -OutputPath 'TestDrive:\ref').Status | Should -Be 'Reference'
    }

    It 'keeps a missing script in the results' {
        $result = Convert-VbsScript -Path 'TestDrive:\gone.vbs' -OutputPath 'TestDrive:\gone' -ErrorAction SilentlyContinue
        $result.Status  | Should -Be 'Failed'
        $result.Warning | Should -Not -BeNullOrEmpty
    }

    It 'forgets the variables of the previous script' {
        $first  = Join-Path $TestDrive 'first.vbs'
        $second = Join-Path $TestDrive 'second.vbs'
        Set-Content -LiteralPath $first -Value 'strPath = "C:\A"', 'f.CreateFolder strPath'
        Set-Content -LiteralPath $second -Value 'f.CreateFolder "C:\B"', 'f.CreateFolder strPath'
        $first, $second | ForEach-Object { (Convert-VbsScript -Path $_ -OutputPath 'TestDrive:\forget').Status } |
            Should -Be @('FullyConverted', 'ReviewNeeded')
    }

    It 'handles an empty file' {
        $path = Join-Path $TestDrive 'empty.vbs'
        $null = New-Item -Path $path -ItemType File
        (Convert-VbsScript -Path $path -OutputPath 'TestDrive:\empty' -ErrorAction Stop).Status | Should -Be 'NotConvertible'
    }

    It 'converts MapDrives.vbs without PSScriptAnalyzer findings and leaves the original unchanged' {
        $path   = Join-Path $samples 'MapDrives.vbs'
        $before = (Get-FileHash -LiteralPath $path).Hash

        $result = Convert-VbsScript -Path $path -OutputPath 'TestDrive:\map'

        $result.Findings | Should -BeNullOrEmpty
        $result.OutputFile | Should -Exist
        (Get-FileHash -LiteralPath $path).Hash | Should -Be $before
    }

    It 'writes nothing with -WhatIf' {
        Convert-VbsScript -Path (Join-Path $samples 'MapDrives.vbs') -OutputPath 'TestDrive:\whatif' -WhatIf
        'TestDrive:\whatif' | Should -Not -Exist
    }

    It 'does not overwrite an earlier result without -Force' {
        $arguments = @{ Path = Join-Path $samples 'MapDrives.vbs'; OutputPath = 'TestDrive:\twice' }
        $null = Convert-VbsScript @arguments
        { Convert-VbsScript @arguments -ErrorAction Stop } | Should -Throw '*already exists*'
        (Convert-VbsScript @arguments -Force).Status | Should -Be 'FullyConverted'
    }
}

Describe 'Converted scripts when they run' {
    BeforeAll {
        # Old VBScripts are saved as ANSI. With another encoding the accent in the folder name goes wrong.
        function Write-VbsFile ([string]$Path, [string[]]$Line) {
            [System.IO.File]::WriteAllLines($Path, $Line, [System.Text.Encoding]::GetEncoding(1252))
        }
    }

    BeforeEach {
        $folder = Join-Path $TestDrive "Jan$([char]0xE9)"   # 0xE9 = e with an accent
        $vbs    = Join-Path $TestDrive 'test.vbs'
        $code   = "If Not objFSO.FolderExists(""$folder"") Then objFSO.CreateFolder ""$folder"""
        Remove-Item -LiteralPath $folder -ErrorAction SilentlyContinue
    }

    It 'creates the folder, also with an accent in an ANSI file' {
        Write-VbsFile -Path $vbs -Line $code
        $result = Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force
        $null = & $result.OutputFile
        $folder | Should -Exist
    }

    It 'refuses to run a script that needs review' {
        Write-VbsFile -Path $vbs -Line $code, 'objShell.Run "notepad.exe"'
        $result = Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force
        $result.OutputFile | Should -BeLike '*.review.ps1'
        { & $result.OutputFile } | Should -Throw '*Not reviewed yet*'
        $folder | Should -Not -Exist
    }

    It 'follows the right branch of If ... Else when the file <State>' -ForEach @(
        @{ State = 'exists';         Exists = $true;  Expected = 'new' }
        @{ State = 'does not exist'; Exists = $false; Expected = 'missing' }
    ) {
        $work    = (New-Item -ItemType Directory -Path (Join-Path $TestDrive "branch-$Exists")).FullName
        $source  = Join-Path $work 'source.txt'
        $new     = Join-Path $work 'new'
        $missing = Join-Path $work 'missing'
        if ($Exists) { Set-Content -LiteralPath $source -Value 'text' }

        Write-VbsFile -Path $vbs -Line @(
            "If f.FileExists(""$source"") Then"
            "    f.CopyFile ""$source"", ""$new"""
            'Else'
            "    f.CreateFolder ""$missing"""
            'End If'
        )
        $null = & (Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force).OutputFile

        (Get-ChildItem -LiteralPath $work | Where-Object Name -NE 'source.txt').Name | Should -Be $Expected
    }

    It 'stops at the first error, as VBScript does' {
        # Creating a folder that already exists is an error in both languages.
        Write-VbsFile -Path $vbs -Line "f.CreateFolder ""$TestDrive""", "f.CreateFolder ""$folder"""
        $result = Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force
        { & $result.OutputFile } | Should -Throw
        $folder | Should -Not -Exist
    }

    It 'reacts to an error with Err.Number: <Name>' -ForEach @(
        @{ Name = 'an error';             First = 'f.CreateFolder "{0}"';                       Reacts = $true }
        @{ Name = 'an error, cleared';    First = 'f.CreateFolder "{0}"', 'Err.Clear';          Reacts = $false }
        @{ Name = 'no error';             First = 'If f.FolderExists("{0}\x") Then Err.Clear';  Reacts = $false }
    ) {
        $code = @('On Error Resume Next') + ($First -replace '\{0\}', "$TestDrive") +
            @('If Err.Number <> 0 Then', "f.CreateFolder ""$folder""", 'End If')
        Write-VbsFile -Path $vbs -Line $code
        $null = & (Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force).OutputFile
        Test-Path -LiteralPath $folder | Should -Be $Reacts
    }

    It 'deletes files but not folders' {
        $work = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'delete')
        $null = New-Item -ItemType Directory -Path (Join-Path $work 'folder.tmp')
        foreach ($name in 'a.tmp', 'b.tmp', 'keep.txt') { Set-Content -LiteralPath (Join-Path $work $name) -Value 'x' }

        Write-VbsFile -Path $vbs -Line "f.DeleteFile ""$(Join-Path $work '*.tmp')"""
        & (Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force).OutputFile
        (Get-ChildItem -LiteralPath $work).Name | Sort-Object | Should -Be @('folder.tmp', 'keep.txt')
    }

    It 'fills in an environment variable' {
        $env:VBSMIGRATION_TEST = $folder
        Write-VbsFile -Path $vbs -Line 'f.CreateFolder s.ExpandEnvironmentStrings("%VBSMIGRATION_TEST%")'
        $null = & (Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force).OutputFile
        Remove-Item -LiteralPath 'Env:VBSMIGRATION_TEST'
        $folder | Should -Exist
    }

    # Only on GitHub Actions, so it never touches a drive Y: that someone really uses.
    # C$ of the same computer stands in for a file server.
    Context 'network drives' -Skip:(-not $env:GITHUB_ACTIONS) {
        BeforeAll {
            # Every script gets its own powershell.exe, as at a logon. Returns the exit code: 0 is no error.
            function Invoke-Converted ([string[]]$Line) {
                Write-VbsFile -Path $vbs -Line $Line
                $file = (Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force).OutputFile
                $null = cmd.exe /c "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""$file"" 2>&1"
                $LASTEXITCODE
            }
            function Get-DriveY { (Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='Y:'").ProviderName }
        }

        AfterEach { $null = cmd.exe /c 'net.exe use Y: /delete /y 2>&1' }

        It 'maps a drive that Windows does not remember, and removes it in a later script' {
            Invoke-Converted 'n.MapNetworkDrive "Y:", "\\localhost\C$"' | Should -Be 0
            Get-DriveY | Should -Be '\\localhost\C$'
            'HKCU:\Network\Y' | Should -Not -Exist

            Invoke-Converted 'n.RemoveNetworkDrive "Y:"' | Should -Be 0
            Get-DriveY | Should -BeNullOrEmpty
        }

        It 'removes a drive that was there before and maps the letter again' {
            $null = net.exe use Y: '\\localhost\C$' /persistent:no
            Invoke-Converted 'n.RemoveNetworkDrive "Y:"', 'n.MapNetworkDrive "Y:", "\\localhost\ADMIN$"' | Should -Be 0
            Get-DriveY | Should -Be '\\localhost\ADMIN$'
        }

        It 'gives an error for a letter that is in use, and leaves that drive alone' {
            $null = net.exe use Y: '\\localhost\C$' /persistent:yes
            $null = Invoke-Converted 'On Error Resume Next', 'n.MapNetworkDrive "Y:", "\\localhost\ADMIN$"'
            Get-DriveY | Should -Be '\\localhost\C$'
            'HKCU:\Network\Y' | Should -Exist

            Invoke-Converted 'n.MapNetworkDrive "Y:", "\\localhost\ADMIN$"' | Should -Be 1
        }
    }

    It 'writes, reads and deletes registry values' -Skip:($env:OS -ne 'Windows_NT') {
        $key = 'HKCU:\Software\VbsMigrationTest'
        try {
            Write-VbsFile -Path $vbs -Line @(
                's.RegWrite "HKCU\Software\VbsMigrationTest\Sub\Old", "text"'
                's.RegWrite "HKCU\Software\VbsMigrationTest\Sub\Number", 5, "REG_DWORD"'
                'x = s.RegRead("HKCU\Software\VbsMigrationTest\Sub\Number")'
                's.RegWrite "HKCU\Software\VbsMigrationTest\Sub\New", x & "!", "REG_SZ"'
                's.RegDelete "HKCU\Software\VbsMigrationTest\Sub\Old"'
            )
            & (Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force).OutputFile

            # Number still has to be there after New was written to the same key.
            $values = Get-ItemProperty -LiteralPath "$key\Sub"
            $values.Number | Should -Be 5
            $values.New | Should -Be '5!'
            $values.PSObject.Properties.Name | Should -Not -Contain 'Old'

            # The rule assumes that RegWrite without a type writes text. Check that with the real RegWrite.
            (New-Object -ComObject WScript.Shell).RegWrite('HKCU\Software\VbsMigrationTest\Sub\Default', 'text')
            (Get-Item -LiteralPath "$key\Sub").GetValueKind('Default') | Should -Be 'String'
        }
        finally {
            Remove-Item -LiteralPath $key -Recurse -ErrorAction SilentlyContinue
        }
    }
}
