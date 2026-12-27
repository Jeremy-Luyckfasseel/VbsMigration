@{
    Name     = 'RemoveNetworkDrive'
    # objNetwork.RemoveNetworkDrive "P:"
    Pattern  = '\w+\.RemoveNetworkDrive\s+"(?<drive>[A-Z]):"'
    Values   = @()
    Template = 'Remove-PSDrive -Name {drive}'
}
