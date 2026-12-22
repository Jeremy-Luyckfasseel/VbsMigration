function Convert-VbsBlock {
    <#
    .SYNOPSIS
        Converts the lines of one If ... [Else ...] End If block.
    .DESCRIPTION
        Returns nothing when the block as a whole is not supported: another kind of block (a loop, a function),
        an unknown condition, a block inside the block, or ElseIf.
        A single unknown statement inside a supported block only marks that line.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string[]]$Line
    )

    # First line: If <condition> Then
    if ($Line[0] -notmatch "^\s*If\s+(?<condition>.+?)\s+Then\s*(?:'.*)?$") { return }
    $condition = ConvertTo-PsCondition -VbsCondition $Matches.condition
    if (-not $condition) { return }

    # Last line: End If
    if ($Line.Count -lt 2 -or $Line[-1] -notmatch "^\s*End\s+If\s*(?:'.*)?$") { return }

    # The lines between them: no block inside the block, and no other Else than a plain one (so no ElseIf)
    $body = @($Line | Select-Object -Skip 1 | Select-Object -SkipLast 1)
    $else = "^\s*Else\s*(?:'.*)?$"
    if ($body -match $script:VbsBlockStart) { return }
    if ($body -match '^\s*Else' -notmatch $else) { return }

    ConvertTo-LineResult -Text "if ($condition) {"
    foreach ($bodyLine in $body) {
        if ($bodyLine -match $else) {
            ConvertTo-LineResult -Text '} else {'
            continue
        }
        $result = Convert-VbsLine -Line $bodyLine
        if ($result.Text) { $result.Text = "    $($result.Text)" }
        $result
    }
    ConvertTo-LineResult -Text '}'
}
