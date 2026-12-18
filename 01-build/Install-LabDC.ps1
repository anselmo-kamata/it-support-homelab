<#
.SYNOPSIS
  Turns a fresh Windows Server 2022 VM into DC01: static IP, AD DS forest lab.local, DNS, DHCP.
  Run inside DC01 as the local admin. It runs in two passes (a reboot happens after promotion).
#>
param(
  [Parameter(Mandatory)] [securestring] $DsrmPassword,
  [string] $IP = '10.10.10.10', [string] $Gateway = '10.10.10.1', [string] $Domain = 'lab.local', [string] $NetBios = 'LAB'
)
$ErrorActionPreference = 'Stop'
$nic = Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object -First 1

if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain -eq $false) {
  # Pass 1: network + roles + new forest
  if (-not (Get-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $IP -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $IP -PrefixLength 24 -DefaultGateway $Gateway | Out-Null
  }
  Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses 127.0.0.1
  Install-WindowsFeature AD-Domain-Services, DNS, DHCP -IncludeManagementTools | Out-Null
  Install-ADDSForest -DomainName $Domain -DomainNetbiosName $NetBios -InstallDns `
    -SafeModeAdministratorPassword $DsrmPassword -NoRebootOnCompletion -Force
  'Forest created. Restart DC01 now (on this host a full power off/on, see README).'
}
else {
  # Pass 2: DNS forwarder + DHCP scope for the lab clients
  Set-DnsServerForwarder -IPAddress 1.1.1.1, 8.8.8.8
  Add-DhcpServerInDC -DnsName "dc01.$Domain" -IPAddress $IP
  Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12' -Name ConfigurationState -Value 2  # clear post-install warning
  if (-not (Get-DhcpServerv4Scope -ErrorAction SilentlyContinue)) {
    Add-DhcpServerv4Scope -Name 'LabNet clients' -StartRange 10.10.10.100 -EndRange 10.10.10.199 -SubnetMask 255.255.255.0 -LeaseDuration 8:00:00
    Set-DhcpServerv4OptionValue -ScopeId 10.10.10.0 -Router $Gateway -DnsServer $IP -DnsDomain $Domain
  }
  Get-ADDomain | Select-Object DNSRoot, NetBIOSName, PDCEmulator
  Get-DhcpServerv4Scope | Select-Object ScopeId, StartRange, EndRange, State
}
