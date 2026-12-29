function Invoke-VbsTestRun {
    <#
    .SYNOPSIS
        Runs the old and the new script on the test computer, each from the same start, and returns what they did.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.Runspaces.PSSession]$Session,

        [Parameter(Mandatory)]
        [string]$OldPath,

        [Parameter(Mandatory)]
        [string]$NewPath,

        [Parameter(Mandatory)]
        [string[]]$Folder
    )

    # This block runs on the test computer.
    $test = {
        param([byte[]]$OldScript, [byte[]]$NewScript, [string[]]$Folder)
        $ErrorActionPreference = 'Stop'

        # One line of text for every folder, file (with a hash of the contents) and network drive.
        function Get-State {
            foreach ($item in Get-ChildItem -LiteralPath $Folder -Recurse -Force) {
                if ($item.PSIsContainer) { "Folder $($item.FullName)" }
                else { "File $($item.FullName) $((Get-FileHash -LiteralPath $item.FullName).Hash)" }
            }
            Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 4' |
                ForEach-Object { "Drive $($_.DeviceID) $($_.ProviderName)" }
        }

        # /MIR makes the second folder equal to the first, so it also deletes what is extra there.
        function Copy-Folder ($From, $To) {
            $null = robocopy.exe $From $To /MIR /IS /XJ /R:1 /W:1
            if ($LASTEXITCODE -ge 8) { throw "Could not copy $From to $To (robocopy code $LASTEXITCODE)." }
        }

        foreach ($path in $Folder) {
            if (-not (Test-Path -LiteralPath $path -PathType Container)) { throw "Folder not found on the test computer: $path" }
        }

        $work = "$env:SystemDrive\VbsCompare-$(New-Guid)"
        $null = New-Item -ItemType Directory -Path $work
        [System.IO.File]::WriteAllBytes("$work\old.vbs", $OldScript)
        [System.IO.File]::WriteAllBytes("$work\new.ps1", $NewScript)

        # When this backup fails, the block stops here and nothing has run yet.
        for ($i = 0; $i -lt $Folder.Count; $i++) { Copy-Folder -From $Folder[$i] -To "$work\backup$i" }
        $before = @(Get-State)

        $commands = "cscript.exe //NoLogo $work\old.vbs",
                    "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $work\new.ps1"

        $runs = foreach ($command in $commands) {
            try {
                # cmd.exe writes the error messages (stream 2) to a file. Both languages use that stream for errors.
                cmd.exe /c "$command >nul 2>$work\error.txt"
                [pscustomobject]@{
                    State = @(Get-State)
                    Error = (Get-Content -LiteralPath "$work\error.txt") -join ' '
                }
            }
            finally {
                # Back to the start, for the next script and to leave the test computer as it was.
                Get-State | Where-Object { $_ -like 'Drive *' -and $_ -notin $before } |
                    ForEach-Object { $null = net.exe use $_.Split(' ')[1] /delete /y }
                for ($i = 0; $i -lt $Folder.Count; $i++) { Copy-Folder -From "$work\backup$i" -To $Folder[$i] }
            }
        }
        Remove-Item -LiteralPath $work -Recurse -Force

        [pscustomobject]@{
            Before   = $before
            Old      = $runs[0].State
            OldError = $runs[0].Error
            New      = $runs[1].State
            NewError = $runs[1].Error
        }
    }

    # The scripts are sent as bytes, so their encoding doesn't change.
    $old = [System.IO.File]::ReadAllBytes((Convert-Path -LiteralPath $OldPath))
    $new = [System.IO.File]::ReadAllBytes((Convert-Path -LiteralPath $NewPath))
    Invoke-Command -Session $Session -ScriptBlock $test -ArgumentList $old, $new, $Folder -ErrorAction Stop
}
