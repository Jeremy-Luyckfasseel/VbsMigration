# MapNetworkDrive lines for the converter trials.
# Expected = the correct PowerShell. An empty Expected means: must be marked for review.
@{
    Cases = @(
        @{ Name = 'Plain path'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\Shared"'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\Shared'' -Persist -Scope Global' }
        @{ Name = 'User name added with &'
           Vbs = 'objNetwork.MapNetworkDrive "H:", "\\SRV01\Home\" & objNetwork.UserName'
           Expected = 'New-PSDrive -Name H -PSProvider FileSystem -Root (''\\SRV01\Home\'' + $env:USERNAME) -Persist -Scope Global' }
        @{ Name = 'Other spacing and lower case'
           Vbs = '  net.mapnetworkdrive   "S:"  ,"\\SRV01\"&net.computername'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root (''\\SRV01\'' + $env:COMPUTERNAME) -Persist -Scope Global' }
        @{ Name = 'Comment after the statement'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\Shared" '' the "shared" drive'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\Shared'' -Persist -Scope Global' }
        @{ Name = 'Apostrophe inside the text'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\Jan''s files"'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\Jan''''s files'' -Persist -Scope Global' }
        @{ Name = '& inside the text'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\R & D"'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\R & D'' -Persist -Scope Global' }
        @{ Name = '$ inside the text (hidden share)'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\$data\x"'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\$data\x'' -Persist -Scope Global' }
        @{ Name = 'Two statements with a colon'
           Vbs = 'n.MapNetworkDrive "S:", "\\SRV01\A" : n.MapNetworkDrive "T:", "\\SRV01\B"'
           Expected = 'New-PSDrive -Name S -PSProvider FileSystem -Root ''\\SRV01\A'' -Persist -Scope Global; New-PSDrive -Name T -PSProvider FileSystem -Root ''\\SRV01\B'' -Persist -Scope Global' }
        @{ Name = 'Extra arguments (user, password)'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\Shared", False, "user", "pw"'
           Expected = '' }
        @{ Name = 'Function call in the path'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\" & UCase(strName)'
           Expected = '' }
        @{ Name = 'Built-in function without ()'
           Vbs = 'objNetwork.MapNetworkDrive "S:", "\\SRV01\" & Date'
           Expected = '' }
    )
}
