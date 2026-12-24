@{
    Name     = 'RegWriteNumber'
    # objShell.RegWrite "HKCU\Software\App\Name", 1, "REG_DWORD"
    Pattern  = '\w+\.RegWrite\s+"(?<hive>HKLM|HKCU)\\(?<key>[^"'']+)\\(?<name>[^"''\\]+)"\s*,\s*(?<number>\d{1,9})\s*,\s*"REG_DWORD"'
    Values   = @()
    # RegWrite also creates the key. Only when it's missing, because New-Item -Force empties a key that exists.
    Template = 'if (-not (Test-Path -LiteralPath ''{hive}:\{key}'')) { $null = New-Item -Path ''{hive}:\{key}'' -Force }; $null = New-ItemProperty -LiteralPath ''{hive}:\{key}'' -Name ''{name}'' -Value {number} -PropertyType DWord -Force'
}
