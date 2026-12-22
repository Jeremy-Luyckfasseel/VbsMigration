<#
.SYNOPSIS
    Offers faulty scripts to PSScriptAnalyzer and to the PowerShell parser (AST) and shows what each one notices.
.DESCRIPTION
    The faults are the kind a converter could leave behind. They are kept as text in this file,
    so the CI check on our own code does not trip over them. Nothing here is executed.
.EXAMPLE
    .\Compare-ValidateTrial.ps1
#>
#Requires -Modules PSScriptAnalyzer
[CmdletBinding()]
param()

$scripts = [ordered]@{
    'Correct script'                  = 'New-Item -ItemType Directory -Path ''H:\Data'''
    'Missing closing brace'           = 'if (Test-Path -Path ''H:\Data'') { Get-Date'
    'Missing closing quote'           = 'New-Item -ItemType Directory -Path ''H:\Data'
    'VBScript left: If ... Then'      = 'If objFSO.FolderExists("H:\Data") Then'
    'VBScript left: Set x = ...'      = 'Set objFSO = CreateObject("Scripting.FileSystemObject")'
    'VBScript left: method call'      = 'objFSO.CreateFolder "H:\Data"'
    'Alias instead of command'        = 'md ''H:\Data''; cp ''C:\a.ini'' ''H:\Data'''
    'Variable that is never used'     = '$strPath = ''H:\Data'''
    'Typo in the command name'        = 'New-PSDrvie -Name S -PSProvider FileSystem -Root ''\\SRV01\Shared'''
    'Join without parentheses'        = 'New-Item -ItemType Directory -Path ''H:\'' + $env:USERNAME'
    'Correct code, wrong folder'      = 'New-Item -ItemType Directory -Path ''H:\Dta'''
}

$scripts.GetEnumerator() | ForEach-Object {
    # Parser: turns the text into a syntax tree (AST) and fills $parseErrors. It does not run the text.
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($_.Value, [ref]$tokens, [ref]$parseErrors)

    # With the tree we can write our own check: does every command that is called exist on this computer?
    $commands = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)
    $unknown  = $commands | ForEach-Object { $_.GetCommandName() } |
        Where-Object { $_ -and -not (Get-Command -Name $_ -ErrorAction SilentlyContinue) }

    $findings = Invoke-ScriptAnalyzer -ScriptDefinition $_.Value

    [pscustomobject]@{
        Fault            = $_.Key
        PSScriptAnalyzer = if ($findings) { ($findings.RuleName | Select-Object -Unique) -join ', ' } else { '-' }
        Parser           = if ($parseErrors) { 'syntax error' } else { '-' }
        OwnAstCheck      = if ($unknown) { "unknown: $($unknown -join ', ')" } else { '-' }
    }
} | Format-Table -AutoSize -Wrap
