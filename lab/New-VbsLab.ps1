#Requires -RunAsAdministrator
#Requires -Modules Hyper-V
<#
.SYNOPSIS
    Builds the complete test lab (DC01 + SRV01) on a Hyper-V host with one command.

.DESCRIPTION
    Run on the Hyper-V host (your laptop) in an elevated PowerShell. Takes about 30-45 minutes.
      1. Creates a private network 192.168.50.0/24 with NAT for internet access.
      2. Creates DC01 and SRV01. Each VM boots from the Windows Server ISO, with a second small ISO
         holding an answer file (autounattend.xml), so Windows Setup installs without questions.
      3. Configures the VMs through PowerShell Direct (no network or login needed):
         DC01 becomes domain controller of lab.local, SRV01 joins the domain.
      4. Runs Initialize-VbsLab.ps1 on DC01 to place the sample VBScripts.
      5. Takes a checkpoint of both VMs.

.PARAMETER IsoPath
    Path to the Windows Server 2025 evaluation ISO.

.PARAMETER LabPath
    Folder for the virtual disks.

.PARAMETER AdminPassword
    Password for Administrator (local, later LAB\Administrator), the DSRM password and labuser1.
    Must contain upper case, lower case and a digit, at least 8 characters.

.EXAMPLE
    .\New-VbsLab.ps1 -IsoPath 'C:\ISO\WindowsServer2025.iso' -AdminPassword (Read-Host -AsSecureString 'Lab password')
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
    [string]$IsoPath,

    [ValidateNotNullOrEmpty()]
    [string]$LabPath = 'C:\VbsLab',

    [Parameter(Mandatory)]
    [securestring]$AdminPassword
)

$ErrorActionPreference = 'Stop'

# Lab settings in one place
$switchName = 'VbsLab'
$gatewayIp  = '192.168.50.1'
$domainName = 'lab.local'
$dcIp       = '192.168.50.10'
$srvIp      = '192.168.50.20'
$vmNames    = 'DC01', 'SRV01'
$localCred  = [pscredential]::new('Administrator', $AdminPassword)
$domainCred = [pscredential]::new('LAB\Administrator', $AdminPassword)

# Small C# helper: IMAPI2 (below) returns the ISO as a COM stream; this copies it into a file.
if (-not ('IsoFileWriter' -as [type])) {
    Add-Type -TypeDefinition @'
using System.IO;
using System.Runtime.InteropServices.ComTypes;
public static class IsoFileWriter {
    public static void Write(string path, object comStream, int blockSize, int totalBlocks) {
        IStream stream = (IStream)comStream;
        byte[] buffer = new byte[blockSize];
        using (FileStream file = File.Create(path)) {
            for (int i = 0; i < totalBlocks; i++) {
                stream.Read(buffer, blockSize, System.IntPtr.Zero);
                file.Write(buffer, 0, blockSize);
            }
        }
    }
}
'@
}

function Export-AnswerIso {
    # Creates a small ISO with autounattend.xml in its root. Windows Setup looks for that file
    # on every CD/DVD drive and then installs without asking anything.
    param([string]$Path, [string]$UnattendXml)

    $folder = Join-Path -Path $env:TEMP -ChildPath ([IO.Path]::GetFileNameWithoutExtension($Path))
    $null = New-Item -ItemType Directory -Path $folder -Force
    Set-Content -Path (Join-Path $folder 'autounattend.xml') -Value $UnattendXml -Encoding UTF8

    # IMAPI2 is the CD/DVD writing component built into Windows; it can also produce an ISO file.
    $fileSystem = New-Object -ComObject 'IMAPI2FS.MsftFileSystemImage'
    $fileSystem.FileSystemsToCreate = 3          # 1 = ISO 9660 + 2 = Joliet (long file names)
    $fileSystem.VolumeName = 'ANSWER'
    $fileSystem.Root.AddTree($folder, $false)
    $result = $fileSystem.CreateResultImage()
    [IsoFileWriter]::Write($Path, $result.ImageStream, $result.BlockSize, $result.TotalBlocks)

    Remove-Item -Path $folder -Recurse -Force
}

function Send-BootKeyPress {
    # A Generation 2 VM shows "Press any key to boot from CD or DVD..." for a few seconds.
    # Hyper-V can type on the VM's virtual keyboard (WMI class Msvm_Keyboard), so we press space.
    param([string]$VmName, [int]$Seconds = 15)

    $vm = Get-CimInstance -Namespace 'root\virtualization\v2' -ClassName 'Msvm_ComputerSystem' -Filter "ElementName='$VmName'"
    $keyboard = Get-CimAssociatedInstance -InputObject $vm -ResultClassName 'Msvm_Keyboard'
    for ($i = 0; $i -lt $Seconds; $i++) {
        $null = Invoke-CimMethod -InputObject $keyboard -MethodName 'TypeKey' -Arguments @{ keyCode = 0x20 }
        Start-Sleep -Seconds 1
    }
}

function Wait-LabVm {
    # Repeats a test inside the VM through PowerShell Direct until it succeeds.
    param([string]$VmName, [pscredential]$Credential, [scriptblock]$Test = { $true }, [int]$TimeoutMinutes = 30)

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline) {
        try {
            $null = Invoke-Command -VMName $VmName -Credential $Credential -ScriptBlock $Test -ErrorAction Stop
            return
        }
        catch {
            Start-Sleep -Seconds 15
        }
    }
    throw "$VmName was not ready after $TimeoutMinutes minutes."
}

# --- 0. Checks ---------------------------------------------------------------
foreach ($name in $vmNames) {
    if (Get-VM -Name $name -ErrorAction SilentlyContinue) {
        throw "VM $name already exists. Remove the old lab first (see docs/lab-setup.md)."
    }
}

# --- 1. Network ----------------------------------------------------------------
Write-Output '[1/5] Network'
if (-not (Get-VMSwitch -Name $switchName -ErrorAction SilentlyContinue)) {
    $null = New-VMSwitch -Name $switchName -SwitchType Internal
    $null = New-NetIPAddress -IPAddress $gatewayIp -PrefixLength 24 -InterfaceAlias "vEthernet ($switchName)"
}
if (-not (Get-NetNat -Name "${switchName}Nat" -ErrorAction SilentlyContinue)) {
    $null = New-NetNat -Name "${switchName}Nat" -InternalIPInterfaceAddressPrefix '192.168.50.0/24'
}

# --- 2. Virtual machines -------------------------------------------------------
Write-Output '[2/5] Virtual machines: Windows Setup runs inside each VM (15-25 minutes)'
$null = New-Item -ItemType Directory -Path $LabPath -Force

# Read the exact edition name from the ISO; the answer file selects the edition by this name.
$iso = Mount-DiskImage -ImagePath $IsoPath -PassThru
try {
    $wim = "$(($iso | Get-Volume).DriveLetter):\sources\install.wim"
    $image = Get-WindowsImage -ImagePath $wim | Where-Object ImageName -Like '*Standard*Desktop*' | Select-Object -First 1
    if (-not $image) { throw 'No "Standard (Desktop Experience)" edition found in this ISO.' }
}
finally {
    Dismount-DiskImage -ImagePath $IsoPath | Out-Null
}

$plainPassword = [System.Security.SecurityElement]::Escape([System.Net.NetworkCredential]::new('', $AdminPassword).Password)
$template = Get-Content -Path (Join-Path $PSScriptRoot 'unattend-template.xml') -Raw

foreach ($name in $vmNames) {
    $vhd       = Join-Path $LabPath "$name.vhdx"
    $answerIso = Join-Path $LabPath "$name-answer.iso"
    $xml = $template.Replace('{{ComputerName}}', $name).Replace('{{AdminPassword}}', $plainPassword).Replace('{{ImageName}}', $image.ImageName)
    Export-AnswerIso -Path $answerIso -UnattendXml $xml

    # Leftovers of a failed run (the VM itself doesn't exist, checked in step 0)
    if (Test-Path -Path $vhd) { Remove-Item -Path $vhd -Force }
    $null = New-VHD -Path $vhd -SizeBytes 60GB -Dynamic

    $null = New-VM -Name $name -Generation 2 -MemoryStartupBytes 2GB -VHDPath $vhd -SwitchName $switchName
    Set-VMMemory -VMName $name -DynamicMemoryEnabled $true -MinimumBytes 1GB -MaximumBytes 4GB
    Set-VMProcessor -VMName $name -Count 2
    Set-VM -Name $name -AutomaticCheckpointsEnabled $false            # only our own checkpoint
    $dvd = Add-VMDvdDrive -VMName $name -Path $IsoPath -Passthru      # Windows Server installation
    Add-VMDvdDrive -VMName $name -Path $answerIso                     # autounattend.xml
    Set-VMFirmware -VMName $name -FirstBootDevice $dvd
    Start-VM -Name $name
    Send-BootKeyPress -VmName $name
}

# --- 3. DC01: domain controller ------------------------------------------------
Write-Output '[3/5] DC01: installing Windows, then Active Directory'
Wait-LabVm -VmName 'DC01' -Credential $localCred -TimeoutMinutes 60
Get-VMDvdDrive -VMName 'DC01' | Set-VMDvdDrive -Path $null     # eject both ISOs: installation is done

Invoke-Command -VMName 'DC01' -Credential $localCred -ScriptBlock {
    $adapter = Get-NetAdapter | Select-Object -First 1
    $null = New-NetIPAddress -InterfaceIndex $adapter.ifIndex -IPAddress $using:dcIp -PrefixLength 24 -DefaultGateway $using:gatewayIp
    Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses '127.0.0.1'
    $null = Install-WindowsFeature -Name AD-Domain-Services, GPMC -IncludeManagementTools
    $null = Install-ADDSForest -DomainName $using:domainName -DomainNetbiosName 'LAB' -InstallDns `
        -SafeModeAdministratorPassword $using:AdminPassword -NoRebootOnCompletion -Force -WarningAction SilentlyContinue
}
Stop-VM -Name 'DC01'
Start-VM -Name 'DC01'
Wait-LabVm -VmName 'DC01' -Credential $domainCred -Test { Get-ADDomain }
Invoke-Command -VMName 'DC01' -Credential $domainCred -ScriptBlock {
    Add-DnsServerForwarder -IPAddress '1.1.1.1', '8.8.8.8'
}

# --- 4. SRV01: member server ---------------------------------------------------
Write-Output '[4/5] SRV01: joining the domain'
Wait-LabVm -VmName 'SRV01' -Credential $localCred -TimeoutMinutes 60
Get-VMDvdDrive -VMName 'SRV01' | Set-VMDvdDrive -Path $null
Invoke-Command -VMName 'SRV01' -Credential $localCred -ScriptBlock {
    $adapter = Get-NetAdapter | Select-Object -First 1
    $null = New-NetIPAddress -InterfaceIndex $adapter.ifIndex -IPAddress $using:srvIp -PrefixLength 24 -DefaultGateway $using:gatewayIp
    Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses $using:dcIp
    Add-Computer -DomainName $using:domainName -Credential $using:domainCred
}
Stop-VM -Name 'SRV01'
Start-VM -Name 'SRV01'
Wait-LabVm -VmName 'SRV01' -Credential $domainCred

# --- 5. Sample VBScripts + checkpoint -----------------------------------------
Write-Output '[5/5] Placing sample VBScripts'
$session = New-PSSession -VMName 'DC01' -Credential $domainCred
try {
    Copy-Item -Path $PSScriptRoot -Destination 'C:\VbsLab' -ToSession $session -Recurse -Force
    Invoke-Command -Session $session -ScriptBlock {
        & 'C:\VbsLab\Initialize-VbsLab.ps1' -UserPassword $using:AdminPassword
    }
}
finally {
    Remove-PSSession -Session $session
}

Checkpoint-VM -Name $vmNames -SnapshotName 'Seeded lab'
Write-Output 'Lab ready. Log on with LAB\Administrator in Hyper-V Manager (Connect).'
