@{
    Name     = 'AddPrinter'
    # objNetwork.AddWindowsPrinterConnection "\\SRV01\Printer1"
    Pattern  = '\w+\.AddWindowsPrinterConnection\s+(?<path>VALUE)'
    Values   = @('path')
    Template = 'Add-Printer -ConnectionName {path}'
}
