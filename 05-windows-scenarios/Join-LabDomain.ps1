<#
.SYNOPSIS
  Run on WS01 (local admin): checks the PC gets its network settings from DC01, then joins lab.local.
  The join account is a domain admin here only because it is a lab; in production a delegated join account is used.
#>
param([Parameter(Mandatory)] [pscredential] $Credential)
"PS> ipconfig /all (lab adapter)"
Get-NetIPConfiguration | Where-Object IPv4DefaultGateway | Format-List InterfaceAlias,
  @{n='IPv4Address';e={$_.IPv4Address.IPAddress}}, @{n='Gateway';e={$_.IPv4DefaultGateway.NextHop}},
  @{n='DnsServers';e={($_.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses -join ', '}}
"PS> Resolve-DnsName lab.local / _ldap._tcp.dc._msdcs.lab.local (SRV)"
Resolve-DnsName lab.local -Type A | Format-Table Name, IPAddress -AutoSize
Resolve-DnsName _ldap._tcp.dc._msdcs.lab.local -Type SRV | Where-Object Type -eq SRV | Format-Table Name, NameTarget, Port -AutoSize
"PS> Test-NetConnection dc01.lab.local -Port 389"
Test-NetConnection dc01.lab.local -Port 389 -WarningAction SilentlyContinue | Format-List ComputerName, RemoteAddress, TcpTestSucceeded
"PS> Add-Computer -DomainName lab.local -Restart"
Add-Computer -DomainName lab.local -Credential $Credential -Force -PassThru | Format-List ComputerName, HasSucceeded
shutdown.exe /r /t 15 /c "Joined lab.local"   # restart in 15 s, after this log is returned
