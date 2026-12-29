@{
    Name     = 'RemoveNetworkDrive'
    # objNetwork.RemoveNetworkDrive "P:"
    Pattern  = '\w+\.RemoveNetworkDrive\s+"(?<drive>[A-Z]):"'
    Values   = @()
    # Not Remove-PSDrive: that gives no error, but leaves a drive connected that was mapped before this script started.
    # -Force: don't ask for confirmation.
    Template = 'Remove-SmbMapping -LocalPath ''{drive}:'' -Force'
}
