# Load every function file. Private functions are internal helpers,
# Public functions are the commands a user can run.
$private = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -ErrorAction SilentlyContinue)
$public  = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public')  -Filter '*.ps1' -ErrorAction SilentlyContinue)

foreach ($file in @($private + $public)) {
    try {
        . $file.FullName
    }
    catch {
        Write-Error "Failed to load $($file.FullName): $_"
    }
}

# What a VBScript argument may look like: "text", objNetwork.UserName, or several of these joined with &.
# (?i: ) ignores upper and lower case, because [regex]::Matches() doesn't do that by default.
$script:VbsTerm  = '(?i:"(?:[^"]|"")*"|\w+\.(?:UserName|ComputerName|UserDomain)\b)'
$script:VbsValue = "$script:VbsTerm(?:\s*&\s*$script:VbsTerm)*"

# Load the conversion rules, one file per VBScript statement.
$script:VbsRules = Get-ChildItem -Path (Join-Path $PSScriptRoot 'Rules') -Filter '*.psd1' |
    ForEach-Object { Import-PowerShellDataFile -LiteralPath $_.FullName }

Export-ModuleMember -Function $public.BaseName
