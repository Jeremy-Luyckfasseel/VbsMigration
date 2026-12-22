function Convert-VbsLine {
    <#
    .SYNOPSIS
        Converts one line of VBScript. A line that is not supported comes back as a REVIEW comment.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Line
    )

    # Empty lines and comments
    if ($Line -match '^\s*$') { return ConvertTo-LineResult -Text '' }
    if ($Line -match "^\s*'(?<comment>.*)$") { return ConvertTo-LineResult -Text "#$($Matches.comment)" }

    # If on one line: If <condition> Then <statement>
    if ($Line -match '^\s*If\s+(?<condition>.+?)\s+Then\s+(?<action>\S.*)$') {
        $found     = $Matches
        $condition = ConvertTo-PsCondition -VbsCondition $found.condition
        $action    = Convert-VbsLine -Line $found.action
        # Nothing (Dim) or a # line (comment, REVIEW) can't stand between { }
        if ($condition -and $action.Text -notmatch '^(?:#|$)') {
            return ConvertTo-LineResult -Text "if ($condition) { $($action.Text) }" -IsAction:$action.IsAction -Warning $action.Warning
        }
    }

    # All other statements come from the files in Rules
    foreach ($rule in $script:VbsRules) {
        $pattern = $rule.Pattern.Replace('VALUE', $script:VbsValue)

        # ^ and $: the whole line must match. Only a comment may follow the statement.
        if ($Line -match "^\s*$pattern\s*(?:'.*)?$") {
            $found = $Matches
            $text  = $rule.Template
            $known = $true
            foreach ($name in $found.Keys | Where-Object { $_ -is [string] }) {
                $value = if ($name -in $rule.Values) { ConvertTo-PsValue $found[$name] } else { $found[$name] }
                if ($value) { $text = $text.Replace("{$name}", $value) } else { $known = $false }
            }
            if (-not $known) { break }     # a name without a value, so this line needs review

            if ($found.variable) { $null = $script:VbsVariables.Add($found.variable) }
            return ConvertTo-LineResult -Text $text -IsAction:(-not $rule.Declaration) -Warning $rule.Warning
        }
    }

    # No rule fits
    ConvertTo-LineResult -Text "# REVIEW: $Line" -NeedsReview
}
