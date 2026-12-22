@{
    Name     = 'MapNetworkDrive'
    # objNetwork.MapNetworkDrive "H:", "\\server\share"
    Pattern  = '\w+\.MapNetworkDrive\s+"(?<drive>[A-Z]):"\s*,\s*(?<path>VALUE)'
    Values   = @('path')
    # Without -Scope Global the drive disappears when the logon script ends.
    Template = 'New-PSDrive -Name {drive} -PSProvider FileSystem -Root {path} -Persist -Scope Global'
}
