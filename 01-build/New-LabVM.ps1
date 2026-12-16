<#
.SYNOPSIS
  Creates a lab VM in VirtualBox and starts an unattended Windows install. Safe to re-run.

.DESCRIPTION
  Lab network: VirtualBox NAT Network "LabNet" 10.10.10.0/24 (VirtualBox DHCP off,
  DC01 hands out addresses). All VMs live on D:\homelab\vms.

.EXAMPLE
  .\New-LabVM.ps1 -Name DC01 -Iso D:\homelab\iso\WS2022_eval.iso     -OsType Windows2022_64 -MemoryMB 4096 -DiskGB 60 -ImageIndex 2
  .\New-LabVM.ps1 -Name WS01 -Iso D:\homelab\iso\Win11_LTSC_eval.iso -OsType Windows11_64   -MemoryMB 4096 -DiskGB 60 -ImageIndex 1
#>
param(
  [Parameter(Mandatory)] [string] $Name,
  [Parameter(Mandatory)] [string] $Iso,
  [Parameter(Mandatory)] [string] $OsType,
  [int] $MemoryMB = 4096,
  [int] $Cpus = 1,   # 2 vCPUs hang in EFI on this host (Hyper-V/VBS active)
  [int] $DiskGB = 60,
  [int] $ImageIndex = 1,
  [string] $SecretsFile = "$PSScriptRoot\..\.lab-secrets.local.json"
)
$ErrorActionPreference = 'Continue'   # VBoxManage writes progress bars to stderr
$vbox = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
function VBox { & $vbox @args 2>&1 | Where-Object { "$_" -notmatch '^\d+%' } | ForEach-Object { "$_" }
                if ($LASTEXITCODE) { throw "VBoxManage $($args[0]) failed (exit $LASTEXITCODE)" } }
$secrets = Get-Content $SecretsFile -Raw | ConvertFrom-Json

# 1. Lab network (created once)
if (-not ((& $vbox natnetwork list) -join ' ' -match 'LabNet')) {
  VBox natnetwork add --netname LabNet --network 10.10.10.0/24 --enable --dhcp off
}

# 2. VM shell
$vmDir = "D:\homelab\vms\$Name"
if (-not ((& $vbox list vms) -join ' ' -match "`"$Name`"")) { VBox createvm --name $Name --ostype $OsType --register }
VBox modifyvm $Name --memory $MemoryMB --cpus $Cpus --firmware efi --vram 128 `
  --graphicscontroller vboxsvga --nic1 natnetwork --nat-network1 LabNet `
  --clipboard-mode bidirectional --audio-enabled off
if ($OsType -like 'Windows11*') { VBox modifyvm $Name --tpm-type 2.0 }

# 3. Disk + controller
if (-not (Test-Path "$vmDir\$Name.vdi")) { VBox createmedium disk --filename "$vmDir\$Name.vdi" --size ($DiskGB * 1024) --format VDI }
if (-not ((& $vbox showvminfo $Name --machinereadable) -join ' ' -match 'storagecontrollername0="SATA"')) {
  VBox storagectl $Name --name SATA --add sata --controller IntelAhci --portcount 3
}
VBox storageattach $Name --storagectl SATA --port 0 --device 0 --type hdd --medium "$vmDir\$Name.vdi"

# 4. Unattended Windows install (local lab account, guest additions included).
#    Own template: VirtualBox's default writes an empty product key, which eval media rejects.
VBox unattended install $Name --iso $Iso --image-index $ImageIndex `
  --user labadmin --password $secrets.LabAdmin --full-user-name 'Lab Admin' `
  --hostname "$Name.lab.local" --locale en_US --country PL --time-zone 'Central European Standard Time' `
  --script-template "$PSScriptRoot\templates\win_eval_unattended.xml" `
  --install-additions --start-vm headless

Write-Host "$Name created and installing. Watch it with: & '$vbox' startvm $Name --type separate"



