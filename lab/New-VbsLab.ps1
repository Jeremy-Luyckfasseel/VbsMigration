#Requires -RunAsAdministrator
#Requires -Modules Hyper-V
<#
.SYNOPSIS
    Builds the complete test lab (DC01 + SRV01) on a Hyper-V host with one command.

.DESCRIPTION
    Run on the Hyper-V host (your laptop) in an elevated PowerShell. Takes about 30-45 minutes.
      1. Creates a private network 192.168.50.0/24 with NAT for internet access.
      2. Creates DC01 and SRV01: writes Windows Server straight from the ISO into a virtual disk,
         with an answer file so Windows installs without questions.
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

function Invoke-Native {
    # Runs a command-line tool (.exe) and throws when its exit code isn't 0.
    # In Windows PowerShell 5.1, any text on stderr becomes an error when $ErrorActionPreference
    # is 'Stop', so we judge the tool only by its exit code here.
    param([string]$FilePath, [string[]]$ArgumentList)

    $ErrorActionPreference = 'Continue'
    $output = & $FilePath $ArgumentList 2>&1
    if ($LASTEXITCODE -ne 0) { throw "$FilePath $($ArgumentList -join ' ') failed (exit code $LASTEXITCODE): $output" }
}

function Build-LabDisk {
    # Writes Windows from the ISO into a new bootable .vhdx and adds an answer file.
    param([string]$VhdPath, [string]$ComputerName, [string]$WimPath, [int]$ImageIndex, [string]$UnattendXml)

    # A disk left over from a failed run is removed first (the VM itself does not exist yet)
    if (Test-Path -Path $VhdPath) { Remove-Item -Path $VhdPath -Force }
    $null = New-VHD -Path $VhdPath -SizeBytes 60GB -Dynamic
    $disk = Mount-VHD -Path $VhdPath -Passthru | Get-Disk
    try {
        Initialize-Disk -Number $disk.Number -PartitionStyle GPT

        # Boot partition (FAT32). It stays a normal data partition while we write the boot files,
        # because Windows hides the drive letter of a partition that is marked as EFI.
        $efi = New-Partition -DiskNumber $disk.Number -Size 260MB -AssignDriveLetter
        $null = Format-Volume -Partition $efi -FileSystem FAT32 -Confirm:$false
        # Microsoft Reserved partition, required on GPT disks
        $null = New-Partition -DiskNumber $disk.Number -Size 16MB -GptType '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'
        # Windows partition: the rest of the disk
        $win = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
        $null = Format-Volume -Partition $win -FileSystem NTFS -Confirm:$false

        # Read the drive letters again: they are only final after formatting
        $winLetter = (Get-Partition -DiskNumber $disk.Number -PartitionNumber $win.PartitionNumber).DriveLetter
        $efiLetter = (Get-Partition -DiskNumber $disk.Number -PartitionNumber $efi.PartitionNumber).DriveLetter
        if (-not $winLetter -or -not $efiLetter) { throw "No drive letter for the partitions of $ComputerName." }
        $winDrive = "${winLetter}:"
        $efiDrive = "${efiLetter}:"

        Write-Output "    Applying Windows image to $ComputerName (takes a few minutes)"
        $null = Expand-WindowsImage -ImagePath $WimPath -Index $ImageIndex -ApplyPath "$winDrive\"

        # Make the disk bootable. bcdboot.exe can't be used here: on recent Windows builds it
        # loads the new boot store under the same registry name as the host's own store and fails.
        # So we do what bcdboot does, in two steps:
        # 1. copy the UEFI boot manager files from the image to the boot partition
        $bootDir = "$efiDrive\EFI\Microsoft\Boot"
        $null = New-Item -ItemType Directory -Path $bootDir, "$efiDrive\EFI\Boot" -Force
        Copy-Item -Path "$winDrive\Windows\Boot\EFI\*" -Destination $bootDir -Recurse -Force
        Copy-Item -Path "$winDrive\Windows\Boot\Fonts" -Destination $bootDir -Recurse -Force
        Copy-Item -Path "$bootDir\bootmgfw.efi" -Destination "$efiDrive\EFI\Boot\bootx64.efi" -Force

        # 2. create the boot configuration (BCD) with bcdedit: a boot manager that starts one Windows.
        #    'partition=X:' can't be used: X: is a mounted .vhdx on the host, so bcdedit would store
        #    "C:\VbsLab\DC01.vhdx", which doesn't exist inside the VM. Instead:
        #    'boot' = the disk the boot manager was started from, 'locate=' = search the partition with that path.
        $bcd    = "$bootDir\BCD"
        $loader = '{b6aa0bd8-d240-4999-af24-110ca7df1ca3}'   # fixed id for the Windows entry
        # The comma in front of each line keeps every command as its own array
        $commands = @(
            ,@('/createstore', $bcd)
            ,@('/store', $bcd, '/create', '{bootmgr}', '/d', 'Windows Boot Manager')
            ,@('/store', $bcd, '/set', '{bootmgr}', 'device', 'boot')
            ,@('/store', $bcd, '/set', '{bootmgr}', 'path', '\EFI\Microsoft\Boot\bootmgfw.efi')
            ,@('/store', $bcd, '/set', '{bootmgr}', 'timeout', '0')
            ,@('/store', $bcd, '/create', $loader, '/d', 'Windows Server', '/application', 'osloader')
            ,@('/store', $bcd, '/set', $loader, 'device', 'locate=\Windows\system32\winload.efi')
            ,@('/store', $bcd, '/set', $loader, 'osdevice', 'locate=\Windows')
            ,@('/store', $bcd, '/set', $loader, 'path', '\Windows\system32\winload.efi')
            ,@('/store', $bcd, '/set', $loader, 'systemroot', '\Windows')
            ,@('/store', $bcd, '/set', '{bootmgr}', 'default', $loader)
            ,@('/store', $bcd, '/set', '{bootmgr}', 'displayorder', $loader)
        )
        foreach ($arguments in $commands) { Invoke-Native -FilePath 'bcdedit.exe' -ArgumentList $arguments }

        # 3. mark the store as the "system store". Windows Setup only updates a system store, and
        #    'bcdedit /createstore' doesn't set this flag (bcdboot normally does). A BCD file is a
        #    registry hive, so we load it under our own name, set the two flags and unload it.
        #    The registry can't load a hive from FAT32, so we work on a copy on the host's temp folder.
        $tempBcd = Join-Path $env:TEMP "VbsLabBcd-$ComputerName"
        Copy-Item -Path $bcd -Destination $tempBcd -Force
        $commands = @(
            ,@('load', 'HKLM\VbsLabBcd', $tempBcd)
            ,@('add', 'HKLM\VbsLabBcd\Description', '/v', 'System', '/t', 'REG_DWORD', '/d', '1', '/f')
            ,@('add', 'HKLM\VbsLabBcd\Description', '/v', 'TreatAsSystem', '/t', 'REG_DWORD', '/d', '1', '/f')
            ,@('unload', 'HKLM\VbsLabBcd')
        )
        foreach ($arguments in $commands) { Invoke-Native -FilePath 'reg.exe' -ArgumentList $arguments }
        Copy-Item -Path $tempBcd -Destination $bcd -Force
        Remove-Item -Path "$tempBcd*" -Force    # the copy and the .LOG files the registry made

        # Now mark the boot partition as EFI system partition, so the VM firmware boots from it
        Set-Partition -DiskNumber $disk.Number -PartitionNumber $efi.PartitionNumber -GptType '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'

        $panther = New-Item -ItemType Directory -Path "$winDrive\Windows\Panther" -Force
        Set-Content -Path (Join-Path $panther.FullName 'unattend.xml') -Value $UnattendXml -Encoding UTF8
    }
    finally {
        Dismount-VHD -Path $VhdPath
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
Write-Output '[2/5] Virtual machines'
$null = New-Item -ItemType Directory -Path $LabPath -Force
$iso = Mount-DiskImage -ImagePath $IsoPath -PassThru
try {
    $wim = "$(($iso | Get-Volume).DriveLetter):\sources\install.wim"
    $image = Get-WindowsImage -ImagePath $wim | Where-Object ImageName -Like '*Standard*Desktop*' | Select-Object -First 1
    if (-not $image) { throw 'No "Standard (Desktop Experience)" edition found in this ISO.' }

    $plainPassword = [System.Security.SecurityElement]::Escape([System.Net.NetworkCredential]::new('', $AdminPassword).Password)
    $template = Get-Content -Path (Join-Path $PSScriptRoot 'unattend-template.xml') -Raw

    foreach ($name in $vmNames) {
        $vhd = Join-Path $LabPath "$name.vhdx"
        $xml = $template.Replace('{{ComputerName}}', $name).Replace('{{AdminPassword}}', $plainPassword)
        Build-LabDisk -VhdPath $vhd -ComputerName $name -WimPath $wim -ImageIndex $image.ImageIndex -UnattendXml $xml

        $null = New-VM -Name $name -Generation 2 -MemoryStartupBytes 2GB -VHDPath $vhd -SwitchName $switchName
        Set-VMMemory -VMName $name -DynamicMemoryEnabled $true -MinimumBytes 1GB -MaximumBytes 4GB
        Set-VMProcessor -VMName $name -Count 2
        Start-VM -Name $name
    }
}
finally {
    Dismount-DiskImage -ImagePath $IsoPath | Out-Null
}

# --- 3. DC01: domain controller ------------------------------------------------
Write-Output '[3/5] DC01: installing Windows, then Active Directory'
Wait-LabVm -VmName 'DC01' -Credential $localCred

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
Wait-LabVm -VmName 'SRV01' -Credential $localCred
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
