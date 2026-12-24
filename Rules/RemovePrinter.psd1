@{
    Name     = 'RemovePrinter'
    # objNetwork.RemovePrinterConnection "\\SRV01\Printer1"
    Pattern  = '\w+\.RemovePrinterConnection\s+(?<path>VALUE)'
    Values   = @('path')
    Template = 'Remove-Printer -Name {path}'
}
