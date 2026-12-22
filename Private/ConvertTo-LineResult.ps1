function ConvertTo-LineResult {
    <#
    .SYNOPSIS
        Builds the object that describes one converted line, so every line has the same properties.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [string]$Text,             # the PowerShell line
        [switch]$IsAction,         # the line does something (not a comment, declaration or brace)
        [switch]$NeedsReview,      # the line was not converted
        [string]$Warning           # the conversion is an approximation
    )

    [pscustomobject]@{
        Text        = $Text
        IsAction    = [bool]$IsAction
        NeedsReview = [bool]$NeedsReview
        Warning     = $Warning
    }
}
