' GPO logon script: maps the home drive and the shared drive
Dim objNetwork, objFSO
Set objNetwork = CreateObject("WScript.Network")
Set objFSO = CreateObject("Scripting.FileSystemObject")

objNetwork.MapNetworkDrive "H:", "\\SRV01\Home\" & objNetwork.UserName
objNetwork.MapNetworkDrive "S:", "\\SRV01\Shared"

If Not objFSO.FolderExists("H:\Documents") Then objFSO.CreateFolder "H:\Documents"
