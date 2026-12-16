<#
.SYNOPSIS
  Department shares (AGDLP) and the baseline Group Policies for lab.local. Run on DC01.
#>
Import-Module ActiveDirectory, GroupPolicy
$domainDN = (Get-ADDomain).DistinguishedName
$usersOU  = "OU=Users,OU=LAB Company,$domainDN"
$compOU   = "OU=Computers,OU=LAB Company,$domainDN"

# --- 1. Shares: share permission = Authenticated Users Change, real control in NTFS via DL groups
foreach ($dept in 'Finance','HR','Sales','IT') {
  $path = "C:\Shares\$dept"
  New-Item -ItemType Directory -Force $path | Out-Null
  if (-not (Get-SmbShare -Name $dept -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name $dept -Path $path -ChangeAccess 'Authenticated Users' -FolderEnumerationMode AccessBased | Out-Null
  }
  icacls $path /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' 'BUILTIN\Administrators:(OI)(CI)F' "LAB\DL_Share_${dept}_RW:(OI)(CI)M" | Out-Null
}

# --- 2. Default domain password + lockout policy
Set-ADDefaultDomainPasswordPolicy -Identity lab.local -MinPasswordLength 12 -ComplexityEnabled $true `
  -MaxPasswordAge 90.00:00:00 -PasswordHistoryCount 12 -LockoutThreshold 5 `
  -LockoutDuration 00:15:00 -LockoutObservationWindow 00:15:00

# --- 3. GPOs
function Ensure-GPO($name, $target) {
  $g = Get-GPO -Name $name -ErrorAction SilentlyContinue
  if (-not $g) { $g = New-GPO -Name $name; New-GPLink -Name $name -Target $target | Out-Null }
  $g
}

# Drive mapping: S: = the user's department share, through a NETLOGON logon script set on each account
@'
@echo off
whoami /groups | find /i "GG_Finance" >nul && net use S: \\DC01\Finance /persistent:no
whoami /groups | find /i "GG_HR"      >nul && net use S: \\DC01\HR /persistent:no
whoami /groups | find /i "GG_Sales"   >nul && net use S: \\DC01\Sales /persistent:no
whoami /groups | find /i "GG_IT"      >nul && net use S: \\DC01\IT /persistent:no
'@ | Set-Content -Encoding ascii "C:\Windows\SYSVOL\domain\scripts\map-drives.cmd"
Get-ADUser -Filter * -SearchBase $usersOU | Set-ADUser -ScriptPath 'map-drives.cmd'

# U - Screen lock after 10 minutes of inactivity
Ensure-GPO 'U - Screen lock 10 min' $usersOU | Out-Null
$k = 'HKCU\Software\Policies\Microsoft\Windows\Control Panel\Desktop'
Set-GPRegistryValue -Name 'U - Screen lock 10 min' -Key $k -ValueName ScreenSaveActive    -Type String -Value '1'   | Out-Null
Set-GPRegistryValue -Name 'U - Screen lock 10 min' -Key $k -ValueName ScreenSaverIsSecure -Type String -Value '1'   | Out-Null
Set-GPRegistryValue -Name 'U - Screen lock 10 min' -Key $k -ValueName ScreenSaveTimeOut   -Type String -Value '600' | Out-Null

# C - Security baseline for workstations: block USB storage, show logon banner
Ensure-GPO 'C - Workstation baseline' $compOU | Out-Null
Set-GPRegistryValue -Name 'C - Workstation baseline' -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices\{53f5630d-b6bf-11d0-94f2-00a0c91efb8b}' -ValueName Deny_All -Type DWord -Value 1 | Out-Null
Set-GPRegistryValue -Name 'C - Workstation baseline' -Key 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ValueName legalnoticecaption -Type String -Value 'LAB Company' | Out-Null
Set-GPRegistryValue -Name 'C - Workstation baseline' -Key 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ValueName legalnoticetext -Type String -Value 'Authorised use only. Activity may be monitored.' | Out-Null

Get-GPO -All | Select-Object DisplayName, GpoStatus, ModificationTime | Sort-Object DisplayName
Get-SmbShare | Where-Object Name -in 'Finance','HR','Sales','IT' | Select-Object Name, Path, FolderEnumerationMode
