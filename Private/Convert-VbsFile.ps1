function Convert-VbsFile {
    <#
    .SYNOPSIS
        Converts one file: read, convert, check, give it a status and write the result.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$OutputPath,

        # PSScriptAnalyzer, already started by Convert-VbsScript
        [Parameter(Mandatory)]
        [System.Management.Automation.SteppablePipeline]$Analyzer,

        [switch]$Force
    )

    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($file.Extension -ne '.vbs') {
        return [pscustomobject]@{ Status = 'Reference'; ReviewLines = 0; Warning = ''; Findings = ''; OutputFile = $null }
    }

    # Old scripts are usually saved as ANSI (code page 1252). A file with a BOM is recognised by itself.
    $lines = [System.IO.File]::ReadAllLines($file.FullName, [System.Text.Encoding]::GetEncoding(1252))

    $script:VbsVariables.Clear()     # every script starts without variables
    $results     = @(Convert-VbsCode -Line $lines)
    # VBScript stops at the first error, PowerShell continues after most errors. Stop makes them the same.
    $code        = @('$ErrorActionPreference = ''Stop''') + $results.Text -join "`r`n"
    $hasAction   = $results.IsAction -contains $true
    $reviewCount = @($results | Where-Object NeedsReview).Count
    $warnings    = @($results.Warning | Where-Object { $_ } | Select-Object -Unique)

    $findings = @(if ($hasAction) { $Analyzer.Process([pscustomobject]@{ ScriptDefinition = $code }) })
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

        # Keep the original folders: \\SRV01\C$\Scripts becomes <OutputPath>\SRV01\C$\Scripts, and C:\Scripts becomes C\Scripts.
        $folder = Join-Path -Path $OutputPath -ChildPath ($file.DirectoryName -replace '^\\\\' -replace ':')
        $target = Join-Path -Path $folder -ChildPath ($file.BaseName + $extension)

        if ((Test-Path -LiteralPath $target) -and -not $Force) {
            throw "$target already exists. Use -Force to overwrite it."
        }
        if ($PSCmdlet.ShouldProcess($target, 'Write converted script')) {
            $null = New-Item -ItemType Directory -Path $folder -Force
            # With a BOM, because Windows PowerShell 5.1 reads a file without one as ANSI.
            $outputFile = Join-Path -Path (Convert-Path -LiteralPath $folder) -ChildPath ($file.BaseName + $extension)
            [System.IO.File]::WriteAllText($outputFile, $code, [System.Text.UTF8Encoding]::new($true))
        }
    }

    Write-VbsLog -Message "Convert $($file.FullName): $status, $reviewCount line(s) to review"
    [pscustomobject]@{
        Status      = $status
        ReviewLines = $reviewCount
        Warning     = $warnings -join '; '
        Findings    = ($findings | ForEach-Object { "$($_.RuleName): $($_.Message)" }) -join '; '
        OutputFile  = $outputFile
    }
}
