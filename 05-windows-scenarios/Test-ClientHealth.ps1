<#
.SYNOPSIS
  Client-side checks on a domain PC, the ones I run when a user says "the network drive is gone" or "policies aren't applying".
  Run on WS01 as the affected user or an admin.
#>
"PS> nltest /sc_verify:lab.local   (secure channel between this PC and the domain)"
nltest /sc_verify:lab.local
"`nPS> Test-ComputerSecureChannel"
Test-ComputerSecureChannel
"`nPS> w32tm /query /source   (Kerberos fails if the clock is more than 5 minutes off)"
w32tm /query /source
"`nPS> ipconfig /all (DNS and DHCP from DC01)"
Get-NetIPConfiguration | Where-Object IPv4DefaultGateway | Format-List InterfaceAlias,
  @{n='IPv4Address';e={$_.IPv4Address.IPAddress}}, @{n='Gateway';e={$_.IPv4DefaultGateway.NextHop}},
  @{n='DnsServers';e={($_.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses -join ', '}}
"PS> gpupdate /force"
gpupdate /force
"`nPS> gpresult /r /scope computer"
gpresult /r /scope computer
"`nPS> Get-ItemProperty HKLM:\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices\{53f5630d-...} (USB block from 'C - Workstation baseline')"
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices\{53f5630d-b6bf-11d0-94f2-00a0c91efb8b}' | Format-List Deny_All
"PS> Test-Path \\DC01\Sales ; Get-SmbConnection"
Test-Path \\DC01\Sales
