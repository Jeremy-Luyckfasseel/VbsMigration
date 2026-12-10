' Old logon script set on the user account (NETLOGON)
On Error Resume Next
Dim objNetwork, arrPrinters, strPrinter
Set objNetwork = CreateObject("WScript.Network")

objNetwork.RemoveNetworkDrive "P:"
objNetwork.MapNetworkDrive "P:", "\\SRV01\Shared\Projects"

arrPrinters = Array("\\SRV01\Printer1", "\\SRV01\Printer2")
For Each strPrinter In arrPrinters
    objNetwork.AddWindowsPrinterConnection strPrinter
Next
