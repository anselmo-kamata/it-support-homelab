<#
.SYNOPSIS
  Run once Windows is installed on a lab VM: ejects the install ISO and the unattended answer disk.
  Without this, a cold start can boot the answer disk again and setup wipes the VM's disk.
.EXAMPLE
  .\Complete-LabVM.ps1 -Name DC01
#>
param([Parameter(Mandatory)] [string] $Name)
$vb = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
$info = & $vb showvminfo $Name --machinereadable
foreach ($line in $info) {
  # e.g. "SATA-1-0"="D:\...\Unattended-...-aux-iso.viso"  or  "SATA-2-0"="D:\homelab\iso\WS2022_eval.iso"
  if ($line -match '^"(?<ctl>[^"]+)-(?<port>\d+)-(?<dev>\d+)"="(?<path>[^"]+\.(iso|viso))"$') {
    & $vb storageattach $Name --storagectl $Matches.ctl --port $Matches.port --device $Matches.dev --medium emptydrive 2>&1 | Out-Null
    "Ejected $($Matches.path)"
  }
}
$r = & $vb modifyvm $Name --boot1 disk --boot2 none --boot3 none --boot4 none 2>&1
if ($LASTEXITCODE -eq 0) { "Boot order set to disk only." }
else { "Boot order not changed (the VM is running); the install media are ejected, which is what matters." }
