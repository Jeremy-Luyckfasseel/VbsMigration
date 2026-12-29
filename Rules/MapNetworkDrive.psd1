@{
    Name     = 'MapNetworkDrive'
    # objNetwork.MapNetworkDrive "H:", "\\server\share"
    Pattern  = '\w+\.MapNetworkDrive\s+"(?<drive>[A-Z]):"\s*,\s*(?<path>VALUE)'
    Values   = @('path')
    # Without -Persist it's not a real Windows drive, without -Scope Global it disappears when the logon script ends.
    # -Persist also makes Windows remember the drive for the next logon, in this registry key. VBScript doesn't, and
    # mapping a letter that is in use gives an error. $? is true when New-PSDrive worked.
    Template = 'New-PSDrive -Name {drive} -PSProvider FileSystem -Root {path} -Persist -Scope Global; if ($?) { Remove-Item -LiteralPath ''HKCU:\Network\{drive}'' -ErrorAction Ignore }'
}
