<#
.SYNOPSIS
  Break/fix scenarios for the Windows domain (run on DC01 unless noted).
  .\Invoke-ADScenario.ps1 -Scenario 1 -Mode Break
  .\Invoke-ADScenario.ps1 -Scenario 1 -Mode Fix     # prints every command and its output, like a ticket work log
#>
param([Parameter(Mandatory)] [ValidateRange(1,6)] [int] $Scenario,
      [Parameter(Mandatory)] [ValidateSet('Break','Fix','Verify')] [string] $Mode)
Import-Module ActiveDirectory
Import-Module "$PSScriptRoot\..\02-active-directory\HelpdeskAD.psm1" -Force
function Run([scriptblock] $sb) {
  Write-Output ("PS> " + $sb.ToString().Trim())
  try { & $sb 2>&1 | Out-String -Width 160 | ForEach-Object { $_.TrimEnd() } } catch { "  ERROR: $($_.Exception.Message)" }
  ''
}

switch ("$Scenario-$Mode") {
  # 1. Locked out after too many wrong passwords
  '1-Break' { 1..6 | ForEach-Object { $null = (New-Object DirectoryServices.DirectoryEntry('LDAP://dc01.lab.local', 'LAB\anna.nowak', 'wrong-password')).NativeObject 2>$null } }
  '1-Fix'   { Run { Get-UserStatus anna.nowak | Select-Object User, Enabled, LockedOut, BadLogonCount, LastBadPassword, PasswordExpired }
              Run { Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4740} -MaxEvents 1 | Select-Object TimeCreated, @{n='User';e={$_.Properties[0].Value}}, @{n='CallerComputer';e={$_.Properties[1].Value}} }
              Run { Unlock-ADAccount anna.nowak }
              Run { Get-UserStatus anna.nowak | Select-Object User, LockedOut } }

  # 2. "I can't log in" but the account is disabled (left over from an old offboarding mistake)
  '2-Break' { Disable-ADAccount piotr.lis }
  '2-Fix'   { Run { Get-UserStatus piotr.lis | Select-Object User, Enabled, LockedOut, PasswordExpired, LastLogon }
              Run { Get-ADUser piotr.lis -Properties whenChanged, Description | Select-Object SamAccountName, Enabled, whenChanged, Description }
              Run { Enable-ADAccount piotr.lis }
              Run { (Get-ADUser piotr.lis).Enabled } }

  # 3. Password expired
  '3-Break' { Set-ADUser maria.silva -Replace @{pwdLastSet = 0} }
  '3-Fix'   { Run { Get-UserStatus maria.silva | Select-Object User, PasswordExpired, PasswordLastSet }
              Run { Get-ADDefaultDomainPasswordPolicy | Select-Object MaxPasswordAge, MinPasswordLength, LockoutThreshold }
              Run { Set-ADUser maria.silva -ChangePasswordAtLogon $true; 'User sets a new password at the Windows logon screen (Ctrl+Alt+Del > Change a password).' } }

  # 4. "Access denied" on the Sales share for a new Sales colleague
  '4-Break' { Remove-ADGroupMember GG_Sales -Members joao.santos -Confirm:$false }
  '4-Fix'   { Run { Get-SmbShareAccess Sales | Select-Object Name, AccountName, AccessRight }
              Run { (Get-Acl C:\Shares\Sales).Access | Select-Object IdentityReference, FileSystemRights, AccessControlType }
              Run { Get-ADPrincipalGroupMembership joao.santos | Select-Object Name }
              Run { Get-ADGroupMember DL_Share_Sales_RW | Select-Object Name, objectClass }
              Run { Add-ADGroupMember GG_Sales -Members joao.santos }
              Run { Get-ADPrincipalGroupMembership joao.santos | Select-Object Name }
              'Tell the user to sign out and in (new Kerberos ticket with the new group), or run klist purge on the PC.' }

  # 5. DNS: workstation record pointing to an old IP, so remote support to WS01 fails
  '5-Break' { Remove-DnsServerResourceRecord -ZoneName lab.local -Name ws01 -RRType A -Force -ErrorAction SilentlyContinue
              Add-DnsServerResourceRecordA -ZoneName lab.local -Name ws01 -IPv4Address 10.10.10.199 }
  '5-Fix'   { Run { Resolve-DnsName ws01.lab.local -Server 127.0.0.1 | Select-Object Name, IPAddress }
              Run { Test-NetConnection ws01.lab.local -Port 5985 -WarningAction SilentlyContinue | Select-Object ComputerName, RemoteAddress, TcpTestSucceeded }
              Run { Get-DhcpServerv4Lease -ScopeId 10.10.10.0 | Select-Object IPAddress, HostName, AddressState }
              Run { Get-DnsServerResourceRecord -ZoneName lab.local -Name ws01 | Remove-DnsServerResourceRecord -ZoneName lab.local -Force }
              'Next: on WS01 run ipconfig /registerdns (remote session by IP from the DHCP lease, or ask the user), then -Mode Verify.' }
  '5-Verify' { Run { Resolve-DnsName ws01.lab.local -Server 127.0.0.1 -DnsOnly | Select-Object Name, IPAddress }
              Run { Get-DnsClientCache -Entry ws01.lab.local -ErrorAction SilentlyContinue | Select-Object Entry, Data, TimeToLive }
              # The server is right now, but this machine still caches the old answer until its TTL runs out
              Run { Clear-DnsClientCache; 'DNS client cache cleared' }
              Run { Test-NetConnection ws01.lab.local -Port 5985 -WarningAction SilentlyContinue | Select-Object ComputerName, RemoteAddress, TcpTestSucceeded } }

  # 6. New starter onboarding + leaver offboarding (normal requests, not incidents)
  '6-Break' { }
  '6-Fix'   { $pw = ConvertTo-SecureString $env:LAB_USERPW -AsPlainText -Force   # set by Invoke-InLab.ps1
              Run { New-Starter -FirstName Lena -LastName Kurek -CopyGroupsFrom kasia.zielinska -Ticket REQ-1001 -InitialPassword $pw }
              Run { Remove-Leaver -Identity marek.duda -Ticket REQ-1002 } }
}
