@{
    Name     = 'CreateFolder'
    # objFSO.CreateFolder "H:\Documents"
    Pattern  = '\w+\.CreateFolder\s+(?<path>VALUE)'
    Values   = @('path')
    Template = 'New-Item -ItemType Directory -Path {path}'
}
