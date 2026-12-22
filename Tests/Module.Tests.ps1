# Pester shares variables between BeforeAll and It blocks, which PSScriptAnalyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Variables are used in other Pester blocks')]
param()

BeforeAll {
    $repoRoot     = Split-Path -Path $PSScriptRoot -Parent
    $manifestPath = Join-Path -Path $repoRoot -ChildPath 'VbsMigration.psd1'
    $configPath   = Join-Path -Path $repoRoot -ChildPath 'Config/VbsMigration.config.example.psd1'
}

Describe 'VbsMigration module' {
    It 'has a valid module manifest' {
        { Test-ModuleManifest -Path $manifestPath -ErrorAction Stop } | Should -Not -Throw
    }

    It 'imports without errors' {
        { Import-Module -Name $manifestPath -Force -ErrorAction Stop } | Should -Not -Throw
    }
}

Describe 'Example configuration' {
    BeforeAll {
        $config = Import-PowerShellDataFile -Path $configPath
    }

    It 'contains the key <_>' -ForEach @('Domain', 'Servers', 'ScanSources', 'OutputPath', 'LogPath') {
        $config.Keys | Should -Contain $_
    }
}
