@{
    Name     = 'RegDelete'
    # objShell.RegDelete "HKCU\Software\App\Name". With \ at the end it deletes a whole key: that goes to review.
    Pattern  = '\w+\.RegDelete\s+"(?<hive>HKLM|HKCU)\\(?<key>[^"'']+)\\(?<name>[^"''\\*?\[]+)"'
    Values   = @()
    Template = 'Remove-ItemProperty -LiteralPath ''{hive}:\{key}'' -Name ''{name}'''
}
