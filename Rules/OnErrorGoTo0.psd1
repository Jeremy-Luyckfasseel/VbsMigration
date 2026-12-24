@{
    Name        = 'OnErrorGoTo0'
    # Ends On Error Resume Next: from here an error stops the script again. VBScript also clears Err.
    Pattern     = 'On\s+Error\s+GoTo\s+0'
    Values      = @()
    Template    = '$ErrorActionPreference = ''Stop''; $Error.Clear()'
    Declaration = $true
}
