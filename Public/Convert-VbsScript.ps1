function Convert-VbsScript {
    <#
    .SYNOPSIS
        Converts a VBScript file to PowerShell and checks the result with PSScriptAnalyzer.
    .DESCRIPTION
        Every line is compared with the rules in the Rules folder. The original file is never changed.
        The status of a script is one of these:
        - FullyConverted: every line was recognised. This doesn't prove that the script behaves the same.
        - ReviewNeeded:   at least one line was not converted, or PSScriptAnalyzer found an error.
                          The result is a .review.ps1 file that refuses to run until someone has checked it.
        - NotConvertible: nothing in the script can be converted. No file is written.
        The property Warning tells when a translation is only an approximation, such as On Error Resume Next.
    .PARAMETER Path
        The .vbs file. Accepts the output of Find-VbsUsage.
    .PARAMETER OutputPath
        Folder for the converted scripts. It is created when it doesn't exist.
    .PARAMETER Force
        Overwrite a converted script from an earlier run.
    .EXAMPLE
        Convert-VbsScript -Path .\lab\samples\MapDrives.vbs -OutputPath .\Output
    .EXAMPLE
        Find-VbsUsage -Path C:\Scripts | Convert-VbsScript -OutputPath .\Output -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [ValidatePattern('\.vbs$')]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$OutputPath,

        [switch]$Force
    )

    process {
        try {
            $file = Get-Item -LiteralPath $Path -ErrorAction Stop

            # Old scripts are usually saved as ANSI (code page 1252). A file with a BOM is recognised by itself.
            $lines = [System.IO.File]::ReadAllLines($file.FullName, [System.Text.Encoding]::GetEncoding(1252))

            $results     = @(Convert-VbsCode -Line $lines)
            $code        = $results.Text -join "`r`n"
            $hasAction   = $results.IsAction -contains $true
            $reviewCount = @($results | Where-Object NeedsReview).Count
            $warnings    = @($results.Warning | Where-Object { $_ } | Select-Object -Unique)

            $findings = @(if ($hasAction) { Invoke-ScriptAnalyzer -ScriptDefinition $code -ErrorAction Stop })
            $errors   = @($findings | Where-Object { $_.Severity -in 'Error', 'ParseError' })

            $status = if (-not $hasAction) { 'NotConvertible' }
                      elseif ($reviewCount -gt 0 -or $errors.Count -gt 0) { 'ReviewNeeded' }
                      else { 'FullyConverted' }

            $outputFile = $null
            if ($status -ne 'NotConvertible') {
                $extension = '.ps1'
                if ($status -eq 'ReviewNeeded') {
                    $extension = '.review.ps1'
                    $code = "throw 'Not reviewed yet. Check every REVIEW line, then remove this line.'`r`n" + $code
                }
                $target = Join-Path -Path $OutputPath -ChildPath ($file.BaseName + $extension)

                if ((Test-Path -LiteralPath $target) -and -not $Force) {
                    throw "$target already exists. Use -Force to overwrite it."
                }
                if ($PSCmdlet.ShouldProcess($target, 'Write converted script')) {
                    $null = New-Item -ItemType Directory -Path $OutputPath -Force
                    # With a BOM, because Windows PowerShell 5.1 reads a file without one as ANSI.
                    $outputFile = Join-Path -Path (Convert-Path -LiteralPath $OutputPath) -ChildPath ($file.BaseName + $extension)
                    [System.IO.File]::WriteAllText($outputFile, $code, [System.Text.UTF8Encoding]::new($true))
                }
            }

            [pscustomobject]@{
                Path        = $file.FullName
                Status      = $status
                ReviewLines = $reviewCount
                Warning     = $warnings -join '; '
                Findings    = ($findings | ForEach-Object { "$($_.RuleName): $($_.Message)" }) -join '; '
                OutputFile  = $outputFile
            }
        }
        catch {
            # Report the problem and continue with the next script from the pipeline.
            Write-Error "Could not convert ${Path}: $_"
        }
    }
}
