# Trial A: one regular expression per statement. Only covers what the five lab samples need.
# Dot-source this file, or run Compare-ConvertTrial.ps1.

# Building blocks for a VBScript value: "text" & objNetwork.UserName & strVariable
# (?i) = ignore case. -match does that by default, but [regex]::Matches below does not.
$term  = '(?i:"(?:[^"]|"")*"|\w+\.(?:UserName|ComputerName|UserDomain)|\w+)'
$value = "$term(?:\s*&\s*$term)*"

function ConvertTo-PsValue {
    param([string]$VbsValue)

    $parts = foreach ($match in [regex]::Matches($VbsValue, $term)) {
        switch -Regex ($match.Value) {
            '^"'              { "'" + $_.Substring(1, $_.Length - 2).Replace('""', '"').Replace("'", "''") + "'"; break }
            '\.UserName$'     { '$env:USERNAME'; break }
            '\.ComputerName$' { '$env:COMPUTERNAME'; break }
            '\.UserDomain$'   { '$env:USERDOMAIN'; break }
            default           { '$' + $_ }
        }
    }
    if (@($parts).Count -eq 1) { $parts } else { '(' + ($parts -join ' + ') + ')' }
}

# The first rule that matches wins. $m holds the named groups of the match.
$rules = @(
    @{ Pattern = 'Dim\s+[\w\s,]+';                  Convert = { '' } }
    @{ Pattern = 'Set\s+\w+\s*=\s*CreateObject\("(?:WScript\.Network|WScript\.Shell|Scripting\.FileSystemObject)"\)'; Convert = { '' } }
    @{ Pattern = 'On\s+Error\s+Resume\s+Next';      Convert = { '$ErrorActionPreference = ''SilentlyContinue''' } }
    @{ Pattern = "\w+\.MapNetworkDrive\s+`"(?<drive>[A-Z]):`"\s*,\s*(?<path>$value)"
       Convert = { param($m) "New-PSDrive -Name $($m.drive) -PSProvider FileSystem -Root $(ConvertTo-PsValue $m.path) -Persist -Scope Global" } }
    @{ Pattern = '\w+\.RemoveNetworkDrive\s+"(?<drive>[A-Z]):"'
       Convert = { param($m) "Remove-PSDrive -Name $($m.drive)" } }
    @{ Pattern = "\w+\.CreateFolder\s+(?<path>$value)"
       Convert = { param($m) "New-Item -ItemType Directory -Path $(ConvertTo-PsValue $m.path)" } }
    @{ Pattern = "\w+\.CopyFile\s+(?<from>$value)\s*,\s*(?<to>$value)"
       Convert = { param($m) "Copy-Item -Path $(ConvertTo-PsValue $m.from) -Destination $(ConvertTo-PsValue $m.to)" } }
    @{ Pattern = "If\s+(?<not>Not\s+)?\w+\.(?:FolderExists|FileExists)\((?<path>$value)\)\s+Then(?:\s+(?<action>[^\s'].*))?"
       Convert = {
           param($m)
           $test = "Test-Path -Path $(ConvertTo-PsValue $m.path)"
           if ($m.not) { $test = "-not ($test)" }
           if (-not $m.action) { return "if ($test) {" }
           $action = Convert-VbsLineRegex -Line $m.action
           if ($null -ne $action) { "if ($test) { $action }" }
       } }
    @{ Pattern = 'Else';                            Convert = { '} else {' } }
    @{ Pattern = 'End\s+If';                        Convert = { '}' } }
)

# Returns the PowerShell line, or $null when the line is not supported.
function Convert-VbsLineRegex {
    param([string]$Line)

    if ($Line -match '^\s*$')         { return '' }
    if ($Line -match "^\s*'(?<c>.*)") { return '#' + $Matches.c }

    foreach ($rule in $rules) {
        # ^ and $ force the whole line to match; an optional comment may follow the statement.
        if ($Line -match "^\s*$($rule.Pattern)\s*(?:'.*)?$") {
            return & $rule.Convert $Matches
        }
    }
    $null
}
