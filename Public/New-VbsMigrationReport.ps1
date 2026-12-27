function New-VbsMigrationReport {
    <#
    .SYNOPSIS
        Writes the conversion results to a CSV and an HTML report.
    .PARAMETER InputObject
        The output of Convert-VbsScript.
    .PARAMETER OutputPath
        Folder for report.csv and report.html. An earlier report in this folder is replaced.
    .EXAMPLE
        Find-VbsUsage -Path C:\Scripts | Convert-VbsScript -OutputPath .\Output | New-VbsMigrationReport -OutputPath .\Output
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [pscustomobject]$InputObject,

        [Parameter(Mandatory)]
        [string]$OutputPath
    )

    # process runs once for every script, end runs once after the last one.
    begin   { $results = [System.Collections.Generic.List[object]]::new() }
    process { $results.Add($InputObject) }
    end {
        if ($results.Count -eq 0) {
            Write-Warning 'There are no results, so no report was written.'
            return
        }
        if (-not $PSCmdlet.ShouldProcess($OutputPath, 'Write report.csv and report.html')) { return }

        $null     = New-Item -ItemType Directory -Path $OutputPath -Force
        $folder   = Convert-Path -LiteralPath $OutputPath     # full path on disk
        $csvFile  = Join-Path -Path $folder -ChildPath 'report.csv'
        $htmlFile = Join-Path -Path $folder -ChildPath 'report.html'

        $results | Export-Csv -LiteralPath $csvFile -NoTypeInformation -Encoding UTF8

        $style   = '<style>body{font-family:sans-serif} td,th{border:1px solid #ccc;padding:4px 8px;text-align:left}</style>'
        $summary = ($results | Group-Object -Property Status | ForEach-Object { "$($_.Name): $($_.Count)" }) -join ', '
        $intro   = "<h1>VBScript migration report</h1><p>$summary</p>" +
                   '<p>FullyConverted means that every line was recognised. It does not prove that the script behaves the same.</p>'

        $score = Get-VbsReadiness -Result $results
        if ($null -ne $score) {
            $intro += "<p>Readiness score: $score%. This is the part of the scripts below that was fully converted. " +
                      "Tasks from Windows itself don't count.</p>"
        }

        $results | ConvertTo-Html -Title 'VBScript migration report' -Head $style -PreContent $intro |
            Set-Content -LiteralPath $htmlFile -Encoding UTF8

        Get-Item -LiteralPath $csvFile, $htmlFile
    }
}
