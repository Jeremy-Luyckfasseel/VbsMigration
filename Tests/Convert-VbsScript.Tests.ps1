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
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\Shared'' -Persist -Scope Global' }
        @{ Name = 'lower case, other spacing and a joined value'
           Vbs = '  net.mapnetworkdrive   "S:"  ,"\\SRV01\"&net.computername'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root (''\\SRV01\'' + $env:COMPUTERNAME) -Persist -Scope Global' }
        @{ Name = 'CreateFolder with a comment behind it'
           Vbs = 'objFSO.CreateFolder "C:\Data" '' the "data" folder'
           Expected = 'New-Item -ItemType Directory -Path ''C:\Data''' }
        @{ Name = 'apostrophe and $ inside text'
           Vbs = 'objFSO.CreateFolder "C:\Jan''s $files"'
           Expected = 'New-Item -ItemType Directory -Path ''C:\Jan''''s $files''' }
        @{ Name = 'If Not ... Then on one line'
           Vbs = 'If Not objFSO.FolderExists("H:\Data") Then objFSO.CreateFolder "H:\Data"'
           Expected = 'if (-not (Test-Path -LiteralPath ''H:\Data'' -PathType Container)) { New-Item -ItemType Directory -Path ''H:\Data'' }' }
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
        @{ Name = 'function call in the path';    Vbs = 'n.MapNetworkDrive "S:", "\\SRV01\" & UCase(strName)' }
        @{ Name = 'unknown name in the path';     Vbs = 'n.MapNetworkDrive "S:", "\\SRV01\" & Date' }
        @{ Name = 'two statements on one line';   Vbs = 'f.CreateFolder "C:\A" : f.CreateFolder "C:\B"' }
        @{ Name = 'If with Else on one line';     Vbs = 'If f.FolderExists("C:\A") Then f.CreateFolder "C:\B" Else f.CreateFolder "C:\C"' }
        @{ Name = 'If with an unknown statement'; Vbs = 'If f.FolderExists("C:\A") Then f.DeleteFolder "C:\A"' }
        @{ Name = 'start of an If block';         Vbs = 'If f.FolderExists("C:\A") Then '' check first' }
        @{ Name = 'registry';                     Vbs = 'objShell.RegWrite "HKLM\SOFTWARE\X", Now, "REG_SZ"' }
    ) {
        InModuleScope VbsMigration -Parameters @{ Vbs = $Vbs } {
            param($Vbs)
            Convert-VbsLine -Line $Vbs
        } | Should -BeNullOrEmpty
    }
}

Describe 'Convert-VbsScript' {
    It 'gives <Script> the status <Status>' -ForEach @(
        @{ Script = 'MapDrives.vbs';     Status = 'FullyConverted' }
        @{ Script = 'Inventory.vbs';     Status = 'NotConvertible' }
        @{ Script = 'NetlogonLogon.vbs'; Status = 'ReviewNeeded' }
    ) {
        $result = Convert-VbsScript -Path (Join-Path $samples $Script) -OutputPath "TestDrive:\status" -Force
        $result.Status | Should -Be $Status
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
    BeforeEach {
        $folder = Join-Path $TestDrive "Jan$([char]0xE9)"   # 0xE9 = e with an accent
        $vbs    = Join-Path $TestDrive 'test.vbs'
        $code   = "If Not objFSO.FolderExists(""$folder"") Then objFSO.CreateFolder ""$folder"""
        Remove-Item -LiteralPath $folder -ErrorAction SilentlyContinue
    }

    It 'creates the folder, also with an accent in an ANSI file' {
        [System.IO.File]::WriteAllText($vbs, $code, [System.Text.Encoding]::GetEncoding(1252))
        $result = Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force
        $null = & $result.OutputFile
        $folder | Should -Exist
    }

    It 'refuses to run a script that needs review' {
        [System.IO.File]::WriteAllText($vbs, "$code`r`nobjShell.Run ""notepad.exe""")
        $result = Convert-VbsScript -Path $vbs -OutputPath $TestDrive -Force
        $result.OutputFile | Should -BeLike '*.review.ps1'
        { & $result.OutputFile } | Should -Throw '*Not reviewed yet*'
        $folder | Should -Not -Exist
    }
}
