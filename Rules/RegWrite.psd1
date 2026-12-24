@{
    Name     = 'RegWrite'
    # objShell.RegWrite "HKCU\Software\App\Name", "text" or the same with , "REG_SZ" behind it (text is the default type)
    Pattern  = '\w+\.RegWrite\s+"(?<hive>HKLM|HKCU)\\(?<key>[^"'']+)\\(?<name>[^"''\\]+)"\s*,\s*(?<value>VALUE)(?:\s*,\s*"REG_SZ")?'
    Values   = @('value')
    # RegWrite also creates the key. Only when it's missing, because New-Item -Force empties a key that exists.
    Template = 'if (-not (Test-Path -LiteralPath ''{hive}:\{key}'')) { $null = New-Item -Path ''{hive}:\{key}'' -Force }; $null = New-ItemProperty -LiteralPath ''{hive}:\{key}'' -Name ''{name}'' -Value {value} -PropertyType String -Force'
}
