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
        - Reference:      not a .vbs file, but a file that mentions one. It has to be changed by hand.
        - Failed:         the script could not be read or written. Warning contains the reason.
        The property Warning tells when a translation is only an approximation, such as On Error Resume Next.
    .PARAMETER Path
        The .vbs file. Accepts the output of Find-VbsUsage.
    .PARAMETER OutputPath
        Folder for the converted scripts. It is created when it doesn't exist. The folders of the originals are kept
        inside it, so two scripts with the same name don't get in each other's way.
    .PARAMETER Server
        Where the script was found. Comes from Find-VbsUsage and is only passed on to the report.
    .PARAMETER Source
        How the script was found. Only passed on to the report.
    .PARAMETER Location
        What refers to the script, such as a task or a GPO. Only passed on to the report.
    .PARAMETER Force
        Overwrite a converted script from an earlier run.
    .EXAMPLE
        Convert-VbsScript -Path .\lab\samples\MapDrives.vbs -OutputPath .\Output
    .EXAMPLE
        Find-VbsUsage -Path C:\Scripts | Convert-VbsScript -OutputPath .\Output -WhatIf
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Convert-VbsFile calls ShouldProcess; -WhatIf and -Confirm are passed on to it')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$OutputPath,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Server,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Source,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Location,

        [switch]$Force
    )

    begin {
        $done = @{}     # results per file, because the same script can be found in several places

        # Starting PSScriptAnalyzer takes longer than checking a script. A steppable pipeline starts it once (Begin),
        # checks one script at a time (Process, in Convert-VbsFile) and stops it after the last one (End).
        $analyzer = { Invoke-ScriptAnalyzer -ErrorAction Stop }.GetSteppablePipeline()
        $analyzer.Begin($true)     # $true: the scripts come in one by one, as from a pipeline
    }

    process {
        if (-not $done.ContainsKey($Path)) {
            $done[$Path] = [pscustomobject]@{
                Status = 'Failed'; ReviewLines = 0; Warning = ''; Findings = ''; OutputFile = $null
            }
            try {
                $done[$Path] = Convert-VbsFile -Path $Path -OutputPath $OutputPath -Analyzer $analyzer -Force:$Force
            }
            catch {
                # Report the problem and continue with the next script from the pipeline.
                $done[$Path].Warning = "$_"
                Write-VbsLog -Level ERROR -Message "Convert ${Path}: $_"
                Write-Error "Could not convert ${Path}: $_"
            }
        }

        [pscustomobject]@{
            Server      = $Server
            Source      = $Source
            Location    = $Location
            Path        = $Path
            Status      = $done[$Path].Status
            ReviewLines = $done[$Path].ReviewLines
            Warning     = $done[$Path].Warning
            Findings    = $done[$Path].Findings
            OutputFile  = $done[$Path].OutputFile
        }
    }

    end { $analyzer.End() }
}
