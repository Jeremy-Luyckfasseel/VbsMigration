@{
    Name        = 'OnErrorResumeNext'
    # VBScript also clears Err here. $Error is the list of errors in PowerShell.
    Pattern     = 'On\s+Error\s+Resume\s+Next'
    Values      = @()
    Template    = '$ErrorActionPreference = ''SilentlyContinue''; $Error.Clear()'
    Declaration = $true
    Warning     = 'On Error Resume Next is an approximation: VBScript skips every error, PowerShell only hides non-terminating errors.'
}
