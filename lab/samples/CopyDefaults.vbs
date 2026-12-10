' Copies the default settings file and names it after this computer
On Error Resume Next
Dim objFSO, objNetwork
Set objFSO = CreateObject("Scripting.FileSystemObject")
Set objNetwork = CreateObject("WScript.Network")

If objFSO.FolderExists("C:\Scripts\Defaults") Then
    objFSO.CopyFile "C:\Scripts\Defaults\app.ini", "C:\Scripts\Legacy\app-" & objNetwork.ComputerName & ".ini"
Else
    objFSO.CreateFolder "C:\Scripts\Defaults"
End If
