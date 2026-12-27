function ConvertTo-PsValue {
    <#
    .SYNOPSIS
        Translates a VBScript argument, such as "\\SRV01\Home\" & objNetwork.UserName, to PowerShell.
        Returns nothing when it contains a name that didn't get a value earlier, such as the function Date.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$VbsValue
    )

    # An argument can have several parts, joined with &.
    $terms = @([regex]::Matches($VbsValue, $script:VbsTerm).Value)

    # Check all names first, because PowerShell can't take back a part that was already converted.
    foreach ($name in $terms -match '^\w+$') {
        if (-not $script:VbsVariables.Contains($name)) { return }
    }

    $parts = foreach ($term in $terms) {
        switch -Regex ($term) {
            '\.UserName$'     { '$env:USERNAME'; break }
            '\.ComputerName$' { '$env:COMPUTERNAME'; break }
            '\.UserDomain$'   { '$env:USERDOMAIN'; break }
            '^\w+\.ExpandEnvironmentStrings\(\s*(?<text>".*")' {
                # Fills in names such as %APPDATA%, as VBScript does.
                "[Environment]::ExpandEnvironmentVariables($(ConvertTo-PsValue $Matches.text))"
                break
            }
            '^\w+$'           { "`$$_"; break }
            default {
                # Text: remove the outer quotes, then turn "" (a quote inside VBScript text) into ".
                $text = $_.Substring(1, $_.Length - 2).Replace('""', '"')
                # Single quotes, because PowerShell replaces variables inside double quotes and VBScript doesn't.
                "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($text) + "'"
            }
        }
    }

    # Joined parts and [Environment]:: need parentheses, otherwise PowerShell doesn't calculate them as an argument.
    if (@($parts).Count -eq 1 -and $parts -notlike '`[*') { $parts } else { '(' + ($parts -join ' + ') + ')' }
}
