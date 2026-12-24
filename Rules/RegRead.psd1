@{
    Name        = 'RegRead'
    # strValue = objShell.RegRead("HKCU\Software\App\Name")
    Pattern     = '(?<variable>[a-z_]\w*)\s*=\s*\w+\.RegRead\(\s*"(?<hive>HKLM|HKCU)\\(?<key>[^"'']+)\\(?<name>[^"''\\*?\[]+)"\s*\)'
    Values      = @()
    # [string], because a number in front of + can't be joined with text in PowerShell.
    Template    = '${variable} = [string](Get-ItemPropertyValue -LiteralPath ''{hive}:\{key}'' -Name ''{name}'')'
    Declaration = $true
}
