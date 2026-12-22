function Find-VbsLogonScript {
    <#
    .SYNOPSIS
        Finds .vbs scripts that are set in a GPO (logon, logoff, startup, shutdown) or on a user account.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Domain,

        [string]$SysvolPath = "\\$Domain\SYSVOL\$Domain"
    )

    foreach ($command in 'Get-GPO', 'Get-ADUser') {
        if (-not (Get-Command -Name $command -ErrorAction SilentlyContinue)) {
            throw "$command was not found. Install the GroupPolicy and ActiveDirectory modules (RSAT)."
        }
    }

    foreach ($gpo in Get-GPO -All -Domain $Domain) {
        [xml]$report = Get-GPOReport -Guid $gpo.Id -ReportType Xml -Domain $Domain

        # local-name() ignores the XML namespaces that a GPO report is full of.
        foreach ($node in $report.SelectNodes("//*[local-name()='Script'][*[local-name()='Command']]")) {
            $finding = ConvertTo-VbsFinding -Server $Domain -Source "GPO $($node.Type) script" `
                -Location "GPO '$($gpo.DisplayName)'" -Command "$($node.Command) $($node.Parameters)"
            if (-not $finding) { continue }

            # Only a file name: the script is somewhere in the folder of this GPO.
            if ($finding.Path -notmatch '\\') {
                $file = Get-ChildItem -LiteralPath (Join-Path $SysvolPath "Policies\{$($gpo.Id)}") -Filter $finding.Path -Recurse -File |
                    Select-Object -First 1
                if ($file) { $finding.Path = $file.FullName }
            }
            $finding
        }
    }

    # One finding per script, because many users can have the same one. The path is relative to NETLOGON.
    $users = Get-ADUser -Filter 'scriptPath -like "*.vbs"' -Properties scriptPath -Server $Domain
    foreach ($group in $users | Group-Object -Property scriptPath) {
        $names = ($group.Group.SamAccountName | Select-Object -First 5) -join ', '
        ConvertTo-VbsFinding -Server $Domain -Source 'User logon script' -Location "$($group.Count) user(s): $names" `
            -Path (Join-Path $SysvolPath "scripts\$($group.Name)")
    }
}
