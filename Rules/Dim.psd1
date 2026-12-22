@{
    Name        = 'Dim'
    # Dim a, b, c. PowerShell variables don't have to be declared, so nothing is written.
    Pattern     = 'Dim\s+\w+(?:\s*,\s*\w+)*'
    Values      = @()
    Template    = ''
    Declaration = $true
}
