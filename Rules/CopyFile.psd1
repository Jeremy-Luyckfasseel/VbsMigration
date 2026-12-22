@{
    Name     = 'CopyFile'
    # objFSO.CopyFile "C:\from.ini", "C:\to.ini". Both versions overwrite an existing file.
    Pattern  = '\w+\.CopyFile\s+(?<from>VALUE)\s*,\s*(?<to>VALUE)'
    Values   = @('from', 'to')
    Template = 'Copy-Item -Path {from} -Destination {to}'
}
