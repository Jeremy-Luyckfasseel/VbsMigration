function Convert-VbsCode {
    <#
    .SYNOPSIS
        Converts all lines of a VBScript. Returns one result per line, in the same order.
    .DESCRIPTION
        Lines outside a block are converted one by one. The lines of a block are collected first and converted together.
        When a block is not supported, all its lines go to review. Otherwise a statement from inside a loop or an If
        would end up in the new script without its condition.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Line
    )

    $script:VbsVariables.Clear()                                # every script starts without variables
    $block = [System.Collections.Generic.List[string]]::new()   # lines of the block we are in
    $depth = 0                                                  # how many blocks are open

    $results = foreach ($current in $Line) {
        if ($current -match $script:VbsBlockStart) { $depth++ }

        if ($depth -eq 0) {
            Convert-VbsLine -Line $current
            continue
        }

        $block.Add($current)
        if ($current -match $script:VbsBlockEnd) { $depth-- }

        if ($depth -eq 0) {
            $converted = Convert-VbsBlock -Line $block
            if ($converted) { $converted }
            else { $block | ForEach-Object { ConvertTo-LineResult -Text "# REVIEW: $_" -NeedsReview } }
            $block.Clear()
        }
    }
    $results

    # A block that never ends
    $block | ForEach-Object { ConvertTo-LineResult -Text "# REVIEW: $_" -NeedsReview }
}
