@{
    Name        = 'OnErrorResumeNext'
    Pattern     = 'On\s+Error\s+Resume\s+Next'
    Values      = @()
    Template    = '$ErrorActionPreference = ''SilentlyContinue'''
    Declaration = $true
    Warning     = 'On Error Resume Next is an approximation: VBScript skips every error, PowerShell only hides non-terminating errors.'
}
