@{
    Name     = 'DeleteFile'
    # objFSO.DeleteFile "C:\Temp\*.tmp". A path with [ goes to review, because PowerShell sees [ ] as a wildcard.
    Pattern  = '\w+\.DeleteFile\s+(?!.*\[)(?<path>VALUE)(?:\s*,\s*False)?'
    Values   = @('path')
    # DeleteFile never deletes a folder, Remove-Item does. That's why folders are filtered out.
    Template = 'Get-Item -Path {path} | Where-Object { -not $_.PSIsContainer } | Remove-Item'
}
