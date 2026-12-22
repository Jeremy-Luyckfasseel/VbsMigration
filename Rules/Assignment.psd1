@{
    Name        = 'Assignment'
    # strPath = "\\SRV01\Shared". The group "variable" tells the converter that this name now has a value.
    Pattern     = '(?<variable>[a-z_]\w*)\s*=\s*(?<value>VALUE)'
    Values      = @('value')
    Template    = '${variable} = {value}'
    Declaration = $true
}
