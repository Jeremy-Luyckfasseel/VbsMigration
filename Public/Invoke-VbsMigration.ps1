function Invoke-VbsMigration {
    <#
    .SYNOPSIS
        Does the whole migration run: find, convert, check and report. Returns a short summary.
    .DESCRIPTION
        Everything it needs comes from the configuration file, so it can also run unattended, for example as a
        scheduled task. The converted scripts and the report are written to OutputPath, the log to LogPath.
        Nothing is changed on the servers.
    .PARAMETER ConfigPath
        Configuration file, see Config\VbsMigration.config.example.psd1.
    .PARAMETER Select
        Show everything that was found in a window (Out-GridView) and continue with the chosen rows only. The report
        and the summary then contain only those. Needs a desktop, so don't use it in a scheduled task.
    .PARAMETER Force
        Overwrite the converted scripts of an earlier run, including changes someone made in them.
    .EXAMPLE
        Invoke-VbsMigration -ConfigPath .\Config\VbsMigration.config.psd1
    .EXAMPLE
        Invoke-VbsMigration -ConfigPath .\Config\VbsMigration.config.psd1 -WhatIf
        Only shows what would be written.
    .EXAMPLE
        Invoke-VbsMigration -ConfigPath .\Config\VbsMigration.config.psd1 -Select
        Choose with Ctrl+click which scripts are converted, then click OK.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'The commands it calls use ShouldProcess; -WhatIf and -Confirm are passed on to them')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$ConfigPath,

        [switch]$Select,

        [switch]$Force
    )

    $config  = Import-VbsConfig -Path $ConfigPath
    $found   = Find-VbsUsage -ConfigPath $ConfigPath
    if ($Select) {
        # -PassThru returns the chosen rows, or nothing when the user clicks Cancel.
        $found = $found | Out-GridView -Title 'Choose the scripts to convert' -PassThru
    }

    $results = @($found | Convert-VbsScript -OutputPath $config.OutputPath -Force:$Force)
    $report  = $results | New-VbsMigrationReport -OutputPath $config.OutputPath

    # One script can be found in several places. Count it once.
    $scripts = @($results | Sort-Object -Property Path -Unique)

    $summary = [ordered]@{ Places = $results.Count; Files = $scripts.Count }
    foreach ($status in 'FullyConverted', 'ReviewNeeded', 'NotConvertible', 'Reference', 'Failed') {
        $summary[$status] = @($scripts | Where-Object Status -EQ $status).Count
    }
    $summary['ReadinessScore'] = Get-VbsReadiness -Result $results
    $summary['Report'] = $report.FullName | Where-Object { $_ -like '*.html' }
    [pscustomobject]$summary
}
