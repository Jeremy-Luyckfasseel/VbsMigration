function Write-VbsLog {
    <#
    .SYNOPSIS
        Adds a line to the log file of today. Without a log folder it only shows the line with -Verbose.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('INFO', 'WARNING', 'ERROR')]
        [string]$Level = 'INFO'
    )

    Write-Verbose $Message
    if (-not $script:VbsLogPath) { return }

    # -WhatIf:$false, because a trial run must be logged too.
    $null = New-Item -ItemType Directory -Path $script:VbsLogPath -Force -WhatIf:$false
    $file = Join-Path -Path $script:VbsLogPath -ChildPath "VbsMigration_$(Get-Date -Format 'yyyy-MM-dd').log"
    Add-Content -LiteralPath $file -Value "$(Get-Date -Format 'HH:mm:ss.fff') [$Level] $Message" -Encoding UTF8 -WhatIf:$false
}
