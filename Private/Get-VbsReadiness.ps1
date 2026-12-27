function Get-VbsReadiness {
    <#
    .SYNOPSIS
        Returns the readiness score: the percentage of the scripts that was fully converted.
    .DESCRIPTION
        Every script counts once, also when it was found in several places. Files that only mention a script
        (Reference) count as not ready, because they have to be changed by hand. Tasks from Windows itself
        don't count, because they are not the company's to migrate.
        Returns nothing when there are no scripts to count.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Result          # output of Convert-VbsScript
    )

    $scripts = @($Result | Where-Object Source -NE 'Scheduled task (Windows)' | Sort-Object -Property Path -Unique)
    if ($scripts.Count -eq 0) { return }

    $ready = @($scripts | Where-Object Status -EQ 'FullyConverted').Count
    # Floor always rounds down, so the score is only 100 when every script was converted.
    [int][math]::Floor(100 * $ready / $scripts.Count)
}
