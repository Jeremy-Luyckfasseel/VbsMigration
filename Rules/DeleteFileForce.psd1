@{
    Name     = 'DeleteFileForce'
    # objFSO.DeleteFile "C:\Temp\*.tmp", True also deletes read-only files.
    Pattern  = '\w+\.DeleteFile\s+(?!.*\[)(?<path>VALUE)\s*,\s*True'
    Values   = @('path')
    # DeleteFile never deletes a folder, Remove-Item does. That's why folders are filtered out.
    Template = 'Get-Item -Path {path} | Where-Object { -not $_.PSIsContainer } | Remove-Item -Force'
}
