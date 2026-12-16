# 02 · Active Directory

Domain `lab.local` on DC01 (Windows Server 2022), with DNS and DHCP on the same server.
Full output of the build: [`evidence/ad-inventory.txt`](evidence/ad-inventory.txt)

## Design

```
lab.local
└── LAB Company
    ├── Users
    │   ├── Finance   (Ewa Kowalska, Piotr Lis, Anna Nowak)
    │   ├── HR        (Jan Wojcik, Maria Silva)
    │   ├── Sales     (Marek Duda, Kasia Zielinska, Joao Santos)
    │   └── IT        (Adam Krol, Tomek Mazur)
    ├── Groups        GG_<Dept> (who you are)  ->  DL_Share_<Dept>_RW (what you can open)
    ├── Computers     new domain PCs land here (redircmp), so computer GPOs apply from the first boot
    └── Disabled Users  leavers, kept disabled before deletion
```

- **One OU per department** so policies and delegation can target a team.
- **AGDLP**: users go into a Global group for their role, the Global group goes into a Domain Local group that holds the permission on the folder. A new person in Finance gets access by joining one group; nobody touches folder permissions.
- **Delegated helpdesk rights**: `GG_Helpdesk` can reset passwords and unlock accounts in `OU=Users` only (Reset Password, `lockoutTime`, `pwdLastSet`). The IT technician does the daily work without being a Domain Admin.
- **Protected OUs**: every OU is protected from accidental deletion.
- **Managers** are set on each account, so onboarding requests can be checked against the org chart.

## Scripts

| Script | What it does |
|---|---|
| [`users.csv`](users.csv) | The staff list (name, department, title, manager) |
| [`New-LabOrgStructure.ps1`](New-LabOrgStructure.ps1) | OUs, groups, accounts from the CSV, managers, helpdesk delegation. Safe to run again |
| [`HelpdeskAD.psm1`](HelpdeskAD.psm1) | Daily helpdesk functions: `Get-UserStatus`, `Unlock-UserAccount`, `Reset-UserPassword`, `New-Starter`, `Remove-Leaver` |

`Get-UserStatus` is the first thing I run when someone "can't log in": enabled, locked out, bad password count and time, password expired or expiry date, account expiry, last logon and groups, in one view. The answer usually tells which of the scenarios in [05](../05-windows-scenarios/) it is.

`Remove-Leaver` disables the account, writes the date, ticket and old groups in the description (so access can be restored or audited), removes the groups and moves the account to `Disabled Users`. Accounts are not deleted on day one.

## DNS and DHCP

- DHCP scope `10.10.10.100-199`, 8-hour lease, options: router `10.10.10.1`, DNS `10.10.10.10`, domain `lab.local`.
- DNS forwarders `1.1.1.1` and `8.8.8.8` for internet names; clients only ever use DC01 as their DNS server, so they can find the domain.
