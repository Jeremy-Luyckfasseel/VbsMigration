' Nightly job: archive the log file and record the last run in the registry
Dim objFSO, objShell
Set objFSO = CreateObject("Scripting.FileSystemObject")
Set objShell = CreateObject("WScript.Shell")

If objFSO.FileExists("C:\Scripts\Legacy\app.log") Then
    objFSO.CopyFile "C:\Scripts\Legacy\app.log", "C:\Scripts\Legacy\Archive\app.log"
End If

objShell.RegWrite "HKLM\SOFTWARE\VbsLab\LastCleanup", Now, "REG_SZ"
