function Compare-VbsScript {
    <#
    .SYNOPSIS
        Runs a VBScript and its converted version on a test computer and compares what they changed.
    .DESCRIPTION
        Both scripts really run, so use a test VM and never a server that is in use. Make a checkpoint first.
        The folders in -Folder are put back after each script, so both start from the same situation.
        Then the files, folders and network drives after both scripts are compared. The Result is one of these:
        - Same:      both scripts made the same changes.
        - Different: the changes differ, or only one of the scripts gave an error. See Differences, OldError and NewError.
        - NoEffect:  neither script changed anything that is compared, so this test proves nothing.
        - Failed:    the comparison itself didn't work. Warning contains the reason.
        Registry, printers and changes outside -Folder are not compared and not put back.
    .PARAMETER Path
        The original .vbs file. Accepts the output of Convert-VbsScript and the rows of report.csv.
    .PARAMETER ConvertedPath
        The converted script, OutputFile in the output of Convert-VbsScript.
    .PARAMETER Session
        PowerShell session to the test VM, made with New-PSSession -ComputerName or New-PSSession -VMName.
    .PARAMETER Folder
        Folders on the test VM that the script may change. Not a whole drive, because everything in them is copied.
    .EXAMPLE
        $session = New-PSSession -ComputerName SRV01
        Compare-VbsScript -Path .\old.vbs -ConvertedPath .\new.ps1 -Session $session -Folder C:\Scripts
    .EXAMPLE
        Import-Csv .\Output\report.csv | Where-Object Status -eq 'FullyConverted' | Sort-Object Path -Unique |
            Compare-VbsScript -Session $session -Folder C:\Scripts
        Compares every script of an earlier run that was fully converted.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string]$Path,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('OutputFile')]
        [string]$ConvertedPath,

        [Parameter(Mandatory)]
        [System.Management.Automation.Runspaces.PSSession]$Session,

        # A drive letter and at least one folder name, without \ at the end
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Z]:(\\[^\\]+)+$')]
        [string[]]$Folder
    )

    process {
        if (-not $PSCmdlet.ShouldProcess($Session.ComputerName, "Run $Path and $ConvertedPath")) { return }

        $result = [pscustomobject]@{
            Path        = $Path
            Computer    = $Session.ComputerName
            Result      = 'Failed'
            Changes     = ''
            Differences = ''
            OldError    = ''
            NewError    = ''
            Warning     = ''
        }
        try {
            $run = Invoke-VbsTestRun -Session $Session -OldPath $Path -NewPath $ConvertedPath -Folder $Folder

            # => is a line that is only there after the script, <= a line that is gone.
            $oldChanges  = @(Compare-Object -ReferenceObject @($run.Before) -DifferenceObject @($run.Old))
            $newChanges  = @(Compare-Object -ReferenceObject @($run.Before) -DifferenceObject @($run.New))
            $differences = @(Compare-Object -ReferenceObject @($run.Old) -DifferenceObject @($run.New))
            $oneFailed   = [bool]$run.OldError -ne [bool]$run.NewError

            $result.Result = if ($differences.Count -gt 0 -or $oneFailed) { 'Different' }
                             elseif ($oldChanges.Count + $newChanges.Count -eq 0) { 'NoEffect' }
                             else { 'Same' }
            $result.Changes     = ($oldChanges | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }) -join '; '
            $result.Differences = ($differences | ForEach-Object {
                $script = if ($_.SideIndicator -eq '<=') { 'old' } else { 'new' }
                "only after the $script script: $($_.InputObject)"
            }) -join '; '
            $result.OldError = $run.OldError
            $result.NewError = $run.NewError

            if ((Get-Content -LiteralPath $ConvertedPath -Raw) -match 'ItemProperty|-Printer') {
                $result.Warning = 'This script uses the registry or a printer. Those are not compared.'
            }
        }
        catch {
            # Report the problem and continue with the next script from the pipeline.
            $result.Warning = "$_"
            Write-Error "Could not compare ${Path}: $_"
        }

        Write-VbsLog -Message "Compare $Path on $($Session.ComputerName): $($result.Result)"
        $result
    }
}
