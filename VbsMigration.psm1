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

# What a VBScript argument may look like: "text", objNetwork.UserName, an environment variable, a variable, or several of these joined with &.
# (?i: ) ignores upper and lower case, because [regex]::Matches() doesn't do that by default.
$script:VbsTerm  = '(?i:"(?:[^"]|"")*"|\w+\.ExpandEnvironmentStrings\(\s*"[^"]*"\s*\)|\w+\.(?:UserName|ComputerName|UserDomain)\b|[a-z_]\w*)'
$script:VbsValue = "$script:VbsTerm(?:\s*&\s*$script:VbsTerm)*"

# Variables that already got a value in the script that is being converted (names ignore upper and lower case).
$script:VbsVariables = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

# Folder for the log file. Find-VbsUsage sets it from the configuration file.
$script:VbsLogPath = $null

# First and last line of a VBScript block. An If only starts a block when nothing follows Then,
# or when the line continues on the next one (_). "Else If" with a space is an Else with a new block inside.
$script:VbsBlockStart = '^\s*(?:(?:Else\s+)?If\b.*(?:\bThen\s*(?:''.*)?|\s_\s*)$|(?:For|Do|While|With|Select\s+Case)\b|(?:(?:Public|Private|Default)\s+)*(?:Sub|Function|Class)\b)'
$script:VbsBlockEnd   = '^\s*(?:End\s+(?:If|Sub|Function|Class|With|Select)|Next|Loop|Wend)\b'

# Load the conversion rules, one file per VBScript statement.
$script:VbsRules = Get-ChildItem -Path (Join-Path $PSScriptRoot 'Rules') -Filter '*.psd1' |
    ForEach-Object { Import-PowerShellDataFile -LiteralPath $_.FullName }

Export-ModuleMember -Function $public.BaseName
