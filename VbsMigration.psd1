@{
    RootModule        = 'VbsMigration.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '5b8f2c1e-7d4a-4e9b-9c3f-2a6e1d0b8f47'
    Author            = 'Jeremy Luyckfasseel'
    Description       = 'Finds VBScript usage, inventories it, converts common patterns to PowerShell and validates the result.'
    PowerShellVersion = '5.1'
    RequiredModules   = @('PSScriptAnalyzer')

    # Public functions are added here one by one as they are written.
    FunctionsToExport = @('Invoke-VbsMigration', 'Find-VbsUsage', 'Convert-VbsScript', 'New-VbsMigrationReport', 'Compare-VbsScript')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
