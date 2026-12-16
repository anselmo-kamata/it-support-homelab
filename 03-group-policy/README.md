# 03 · Group Policy and file shares

Built by [`New-LabPolicies.ps1`](New-LabPolicies.ps1). Real output: [`evidence/gpo-and-shares.txt`](evidence/gpo-and-shares.txt)

## Password and lockout policy (Default Domain Policy)

| Setting | Value | Why |
|---|---|---|
| Minimum length | 12 | Length matters more than complexity rules |
| Complexity | On | |
| Maximum age | 90 days | |
| History | 12 | Stops reusing the last passwords |
| Lockout threshold | 5 wrong attempts | Slows down password guessing |
| Lockout duration / reset counter | 15 minutes | Locks clear on their own; the helpdesk can unlock sooner after checking identity |

## GPOs

| GPO | Linked to | Settings |
|---|---|---|
| `U - Screen lock 10 min` | OU=Users | Password-protected screen saver after 600 s |
| `C - Workstation baseline` | OU=Computers | Blocks USB storage (read and write), logon banner "Authorised use only" |

Naming: `U -` user settings, `C -` computer settings, so it is clear in GPMC where each one should be linked.
Checking on a PC: `gpresult /r` (which GPOs applied) and `gpupdate /force` after a change.

## Shares

| Share | Path | Who can change files |
|---|---|---|
| `\\DC01\Finance` | C:\Shares\Finance | DL_Share_Finance_RW (contains GG_Finance) |
| `\\DC01\HR` | C:\Shares\HR | DL_Share_HR_RW |
| `\\DC01\Sales` | C:\Shares\Sales | DL_Share_Sales_RW |
| `\\DC01\IT` | C:\Shares\IT | DL_Share_IT_RW |

- Share permission is `Authenticated Users: Change`; the real control is NTFS, so there is one place to check when someone gets "Access denied".
- NTFS inheritance is removed and only SYSTEM, Administrators and the department group are left.
- **Access-based enumeration** is on: people only see the folders they can open.
- Each user gets **S:** mapped to their department share by a logon script (`map-drives.cmd` in NETLOGON) that checks group membership.
