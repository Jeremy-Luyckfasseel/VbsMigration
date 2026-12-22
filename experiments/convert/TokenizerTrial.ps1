# Trial B: read the line character by character into tokens, then interpret the tokens.
# Only supports one pattern: MapNetworkDrive.

function Get-VbsToken {
    param([string]$Line)

    $i = 0
    while ($i -lt $Line.Length) {
        $char  = $Line[$i]
        $start = $i
        if ([char]::IsWhiteSpace($char)) { $i++; continue }
        if ($char -eq "'") { return }                       # comment: ignore the rest of the line

        if ($char -eq '"') {
            $text = ''
            $i++
            while ($i -lt $Line.Length) {
                if ($Line[$i] -ne '"')                                     { $text += $Line[$i]; $i++ }
                elseif ($i + 1 -lt $Line.Length -and $Line[$i + 1] -eq '"') { $text += '"'; $i += 2 }
                else                                                       { break }
            }
            $i++
            [pscustomobject]@{ Type = 'Text'; Value = $text }
        }
        elseif ([char]::IsLetterOrDigit($char) -or $char -eq '_') {
            while ($i -lt $Line.Length -and ([char]::IsLetterOrDigit($Line[$i]) -or $Line[$i] -eq '_')) { $i++ }
            [pscustomobject]@{ Type = 'Word'; Value = $Line.Substring($start, $i - $start) }
        }
        else {
            $i++
            [pscustomobject]@{ Type = 'Symbol'; Value = [string]$char }
        }
    }
}

# Returns the PowerShell for one MapNetworkDrive statement, or $null when it is not supported.
function Convert-MapDriveToken {
    param([object[]]$Token)

    # Expected start: object . MapNetworkDrive "X:" ,
    if ($Token.Count -lt 6) { return $null }
    if ($Token[1].Value -ne '.' -or $Token[2].Value -ne 'MapNetworkDrive' -or $Token[4].Value -ne ',') { return $null }
    if ($Token[3].Type -ne 'Text' -or $Token[3].Value -notmatch '^[A-Z]:$') { return $null }

    # The rest must be: value & value & value
    $parts = @()
    $i = 5
    while ($true) {
        if ($i -ge $Token.Count) { return $null }
        if ($Token[$i].Type -eq 'Text') {
            $parts += "'" + $Token[$i].Value.Replace("'", "''") + "'"
            $i++
        }
        elseif ($Token[$i].Type -eq 'Word' -and $i + 2 -lt $Token.Count -and $Token[$i + 1].Value -eq '.') {
            switch ($Token[$i + 2].Value) {
                'UserName'     { $parts += '$env:USERNAME' }
                'ComputerName' { $parts += '$env:COMPUTERNAME' }
                'UserDomain'   { $parts += '$env:USERDOMAIN' }
                default        { return $null }
            }
            $i += 3
        }
        elseif ($Token[$i].Type -eq 'Word') {
            $parts += '$' + $Token[$i].Value
            $i++
        }
        else { return $null }

        if ($i -eq $Token.Count) { break }
        if ($Token[$i].Type -ne 'Symbol' -or $Token[$i].Value -ne '&') { return $null }
        $i++
    }

    $root = if ($parts.Count -eq 1) { $parts[0] } else { '(' + ($parts -join ' + ') + ')' }
    "New-PSDrive -Name $($Token[3].Value[0]) -PSProvider FileSystem -Root $root -Persist -Scope Global"
}

function Convert-VbsLineTokenizer {
    param([string]$Line)

    # A colon outside a string separates two statements on one line.
    $statements = @(, @())
    foreach ($token in Get-VbsToken -Line $Line) {
        if ($token.Type -eq 'Symbol' -and $token.Value -eq ':') { $statements += , @() }
        else { $statements[-1] += $token }
    }

    $converted = foreach ($statement in $statements) {
        $result = Convert-MapDriveToken -Token $statement
        if (-not $result) { return $null }
        $result
    }
    $converted -join '; '
}
