function Convert-VbsBlock {
    <#
    .SYNOPSIS
        Converts the lines of one If ... [ElseIf ...] [Else ...] End If block.
    .DESCRIPTION
        Returns nothing when the block as a whole is not supported: another kind of block (a loop, a function)
        or an unknown condition. The lines between are converted by Convert-VbsCode, so a block inside
        this block comes back here.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string[]]$Line
    )

    # First line: If <condition> Then. Last line: End If.
    if ($Line[0] -notmatch "^\s*If\s+(?<condition>.+?)\s+Then\s*(?:'.*)?$") { return }
    $condition = ConvertTo-PsCondition -VbsCondition $Matches.condition
    if (-not $condition) { return }
    if ($Line.Count -lt 2 -or $Line[-1] -notmatch "^\s*End\s+If\s*(?:'.*)?$") { return }

    # Divide the block in branches (If, ElseIf, Else), each with its own lines. Nothing is converted yet,
    # because an ElseIf that isn't supported must send the whole block to review.
    $branch   = @{ Start = "if ($condition) {"; Lines = [System.Collections.Generic.List[string]]::new() }
    $branches = [System.Collections.Generic.List[object]]::new()
    $branches.Add($branch)
    $depth    = 0     # how many blocks are open inside this block

    foreach ($current in $Line | Select-Object -Skip 1 | Select-Object -SkipLast 1) {
        # An Else inside another block belongs to that block, so only look at depth 0.
        if ($depth -eq 0 -and $current -match '^\s*Else') {
            if ($current -match "^\s*Else\s*(?:'.*)?$") {
                $start = '} else {'
            }
            elseif ($current -match "^\s*ElseIf\s+(?<condition>.+?)\s+Then\s*(?:'.*)?$") {
                $condition = ConvertTo-PsCondition -VbsCondition $Matches.condition
                if (-not $condition) { return }
                $start = "} elseif ($condition) {"
            }
            else { return }

            $branch = @{ Start = $start; Lines = [System.Collections.Generic.List[string]]::new() }
            $branches.Add($branch)
            continue
        }

        if ($current -match $script:VbsBlockStart) { $depth++ }
        if ($current -match $script:VbsBlockEnd)   { $depth-- }
        $branch.Lines.Add($current)
    }

    foreach ($branch in $branches) {
        ConvertTo-LineResult -Text $branch.Start
        foreach ($result in Convert-VbsCode -Line $branch.Lines) {
            if ($result.Text) { $result.Text = "    $($result.Text)" }
            $result
        }
    }
    ConvertTo-LineResult -Text '}'
}
