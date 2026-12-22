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
        $type      = if ($found.test -eq 'FolderExists') { 'Container' } else { 'Leaf' }
        $condition = "Test-Path -LiteralPath $(ConvertTo-PsValue $found.path) -PathType $type"
    }
    # objNetwork.ComputerName = "SRV01", or <> for "not equal"
    elseif ($VbsCondition -match "^(?<not>Not\s+)?(?<left>$script:VbsValue)\s*(?<operator>=|<>)\s*(?<right>`"(?:[^`"]|`"`")*`")$") {
        $found     = $Matches
        # The c stands for case-sensitive: VBScript sees "a" and "A" as different.
        $operator  = if ($found.operator -eq '=') { '-ceq' } else { '-cne' }
        $condition = "$(ConvertTo-PsValue $found.left) $operator $(ConvertTo-PsValue $found.right)"
    }
    else { return }

    if ($found.not) { "-not ($condition)" } else { $condition }
}
