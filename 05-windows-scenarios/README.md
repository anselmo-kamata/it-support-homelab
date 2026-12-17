# 05 · Windows domain incidents

Each scenario is broken on purpose and then fixed by [`Invoke-ADScenario.ps1`](Invoke-ADScenario.ps1), which prints every command and its output like a ticket work log.
[`Run-Scenarios.ps1`](Run-Scenarios.ps1) runs them all and saves the logs in [`evidence/`](evidence/).

### WIN-001 · "I can't log in" (account locked)
- **Check:** `Get-UserStatus anna.nowak` → `LockedOut: True`, `BadLogonCount: 5`, time of the last bad password.
- **Find the source:** event **4740** on the PDC emulator names the computer the bad attempts came from. If it is a PC the user isn't using, the cause is usually an old password saved somewhere (mapped drive, phone mail app), and unlocking alone won't stop it happening again.
- **Fix:** `Unlock-ADAccount` after confirming identity.
- Evidence: [scenario-1.txt](evidence/scenario-1.txt)

### WIN-002 · "I can't log in" (account disabled)
- **Check:** `Enabled: False`, not locked. `whenChanged` shows when it was disabled.
- **Before enabling:** confirm with the manager that the person still works here; a disabled account is often an offboarding that was meant to happen.
- **Fix:** `Enable-ADAccount`.
- Evidence: [scenario-2.txt](evidence/scenario-2.txt)

### WIN-003 · Password expired
- **Check:** `PasswordExpired: True`, policy says 90 days.
- **Fix:** user changes it at the logon screen (Ctrl+Alt+Del › Change a password). For remote users on VPN, this has to happen while connected or the cached password goes out of sync.
- Evidence: [scenario-3.txt](evidence/scenario-3.txt)

### WIN-004 · "Access denied" on the Sales folder
- **Check in order:** share permission → NTFS permission → which group has the permission (`DL_Share_Sales_RW`) → who is in that group (`GG_Sales`) → user's groups.
- **Cause:** João is not in `GG_Sales`.
- **Fix:** add him to `GG_Sales` (not directly to the folder). He signs out and in, or runs `klist purge`, because group membership is read at logon.
- Evidence: [scenario-4.txt](evidence/scenario-4.txt)

### REQ-1001 / REQ-1002 · Joiner and leaver
- **New starter:** `New-Starter -CopyGroupsFrom kasia.zielinska` creates Lena Kurek in Sales with the same groups and manager, password change forced at first logon.
- **Leaver:** `Remove-Leaver marek.duda` disables, records date, ticket and previous groups in the description, removes groups and moves the account to `Disabled Users`.
- Evidence: [scenario-6.txt](evidence/scenario-6.txt)

### WIN-005 · Can't reach WS01 by name (stale DNS record)
- **Check:** `Resolve-DnsName ws01.lab.local` gives 10.10.10.199, but the DHCP lease says WS01 has 10.10.10.100.
- **Impact:** remote PowerShell support (WinRM, port 5985) to `ws01.lab.local` times out.
- **Fix:** delete the wrong `A` record on DC01, run `ipconfig /registerdns` on WS01, check the name now resolves to .100 and port 5985 answers.
- **Gotcha:** the server was right straight away, but the test from DC01 still went to .199, because DC01 had cached the old answer (`Get-DnsClientCache`). `Clear-DnsClientCache` (or `ipconfig /flushdns`) on the machine doing the lookup. The same applies to a user's PC after a DNS change.
- Evidence: [scenario-5.txt](evidence/scenario-5.txt)

### WS01 · Joining a PC to the domain and checking it
Before the join: the PC got its address, gateway and DNS server from DC01's DHCP, found the domain controller through the `_ldap._tcp.dc._msdcs` SRV record and could reach LDAP (port 389). After the join it landed in `OU=Computers` and received `C - Workstation baseline` (USB block `Deny_All = 1`). Secure channel and time source checked with `nltest /sc_verify` and `w32tm`.
- Scripts: [Join-LabDomain.ps1](Join-LabDomain.ps1), [Test-ClientHealth.ps1](Test-ClientHealth.ps1)
- Evidence: [ws01-domain-join.txt](evidence/ws01-domain-join.txt), [ws01-client-health.txt](evidence/ws01-client-health.txt)
