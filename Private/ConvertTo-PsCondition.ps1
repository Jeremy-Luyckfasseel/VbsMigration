function ConvertTo-PsCondition {
    <#
    .SYNOPSIS
        Translates the condition of a VBScript If. Returns nothing when the condition is not supported.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$VbsCondition
    )

    # objFSO.FolderExists("...") or objFSO.FileExists("...")
    if ($VbsCondition -match "^(?<not>Not\s+)?\w+\.(?<test>FolderExists|FileExists)\(\s*(?<path>$script:VbsValue)\s*\)$") {
        $found     = $Matches
        $path      = ConvertTo-PsValue $found.path
        if (-not $path) { return }
        $type      = if ($found.test -eq 'FolderExists') { 'Container' } else { 'Leaf' }
        $condition = "Test-Path -LiteralPath $path -PathType $type"
    }
    # objNetwork.ComputerName = "SRV01", or <> for "not equal"
    elseif ($VbsCondition -match "^(?<not>Not\s+)?(?<left>$script:VbsValue)\s*(?<operator>=|<>)\s*(?<right>`"(?:[^`"]|`"`")*`")$") {
        $found     = $Matches
        $left      = ConvertTo-PsValue $found.left
        if (-not $left) { return }
        # The c stands for case-sensitive: VBScript sees "a" and "A" as different.
        $operator  = if ($found.operator -eq '=') { '-ceq' } else { '-cne' }
        $condition = "$left $operator $(ConvertTo-PsValue $found.right)"
    }
    # Err.Number = 0 (no error so far) or Err.Number <> 0. PowerShell keeps the errors in the list $Error.
    elseif ($VbsCondition -match '^(?<not>Not\s+)?Err(?:\.Number)?\s*(?<operator>=|<>)\s*0$') {
        $found     = $Matches
        $condition = if ($found.operator -eq '=') { '$Error.Count -eq 0' } else { '$Error.Count -gt 0' }
    }
    else { return }

    if ($found.not) { "-not ($condition)" } else { $condition }
}
