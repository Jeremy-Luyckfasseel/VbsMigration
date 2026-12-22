function ConvertTo-PsValue {
    <#
    .SYNOPSIS
        Translates a VBScript argument, such as "\\SRV01\Home\" & objNetwork.UserName, to PowerShell.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$VbsValue
    )

    # An argument can have several parts, joined with &. Translate them one by one.
    $parts = foreach ($match in [regex]::Matches($VbsValue, $script:VbsTerm)) {
        switch -Regex ($match.Value) {
            '\.UserName$'     { '$env:USERNAME'; break }
            '\.ComputerName$' { '$env:COMPUTERNAME'; break }
            '\.UserDomain$'   { '$env:USERDOMAIN'; break }
            default {
                # Text: remove the outer quotes, then turn "" (a quote inside VBScript text) into ".
                $text = $_.Substring(1, $_.Length - 2).Replace('""', '"')
                # Single quotes, because PowerShell replaces variables inside double quotes and VBScript doesn't.
                "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($text) + "'"
            }
        }
    }

    # Joined parts need parentheses, otherwise PowerShell reads + as a separate argument.
    if (@($parts).Count -eq 1) { $parts } else { '(' + ($parts -join ' + ') + ')' }
}
