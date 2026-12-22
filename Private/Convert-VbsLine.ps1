function Convert-VbsLine {
    <#
    .SYNOPSIS
        Converts one line of VBScript. Returns nothing when the line is not supported.
    .OUTPUTS
        Object with Text (the PowerShell line) and IsAction (false for comments and declarations).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Line
    )

    # Empty lines and comments
    if ($Line -match '^\s*$') {
        return [pscustomobject]@{ Text = ''; IsAction = $false }
    }
    if ($Line -match "^\s*'(?<comment>.*)$") {
        return [pscustomobject]@{ Text = '#' + $Matches.comment; IsAction = $false }
    }

    # If on one line: If [Not] objFSO.FolderExists("...") Then <statement>
    if ($Line -match "^\s*If\s+(?<not>Not\s+)?\w+\.(?<test>FolderExists|FileExists)\(\s*(?<path>$script:VbsValue)\s*\)\s+Then\s+(?<action>.+)$") {
        $found  = $Matches
        $action = Convert-VbsLine -Line $found.action
        if (-not $action.IsAction) { return }

        $type      = if ($found.test -eq 'FolderExists') { 'Container' } else { 'Leaf' }
        $condition = "Test-Path -LiteralPath $(ConvertTo-PsValue $found.path) -PathType $type"
        if ($found.not) { $condition = "-not ($condition)" }
        return [pscustomobject]@{ Text = "if ($condition) { $($action.Text) }"; IsAction = $true }
    }

    # All other statements come from the files in Rules
    foreach ($rule in $script:VbsRules) {
        $pattern = $rule.Pattern.Replace('VALUE', $script:VbsValue)

        # ^ and $: the whole line must match. Only a comment may follow the statement.
        if ($Line -match "^\s*$pattern\s*(?:'.*)?$") {
            $found = $Matches
            $text  = $rule.Template
            foreach ($name in $found.Keys | Where-Object { $_ -is [string] }) {
                $value = if ($name -in $rule.Values) { ConvertTo-PsValue $found[$name] } else { $found[$name] }
                $text  = $text.Replace("{$name}", $value)
            }
            return [pscustomobject]@{ Text = $text; IsAction = ($text -ne '') }
        }
    }
}
