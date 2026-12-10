' Shows the operating system name (WMI query)
Dim objWMI, colItems, objItem
Set objWMI = GetObject("winmgmts:\\.\root\cimv2")
Set colItems = objWMI.ExecQuery("SELECT Caption FROM Win32_OperatingSystem")
For Each objItem In colItems
    WScript.Echo objItem.Caption
Next
