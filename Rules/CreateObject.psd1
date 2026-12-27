@{
    Name        = 'CreateObject'
    # Set x = CreateObject("..."), only for the objects whose methods have a rule.
    # The PowerShell commands don't need these objects, so nothing is written.
    Pattern     = 'Set\s+\w+\s*=\s*CreateObject\(\s*"(?:WScript\.Network|Scripting\.FileSystemObject|WScript\.Shell)"\s*\)'
    Values      = @()
    Template    = ''
    Declaration = $true
}
