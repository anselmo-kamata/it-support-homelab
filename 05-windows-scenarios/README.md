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

### WIN-005 · Stale DNS record (needs the WS01 client)
A wrong `A` record for `ws01.lab.local` sends remote support to the wrong address. Check with `Resolve-DnsName`, compare with the DHCP lease, delete the record and let the PC register again (`ipconfig /registerdns`).
