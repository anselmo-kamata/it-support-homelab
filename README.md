# IT Support Home Lab · Anselmo Kamata

A small company network that I built on my own PC to practise and show the work of an L1/L2 IT support engineer: Windows domain, user accounts, group policy, shared folders, Linux servers, a ticketing system and the scripts I use to diagnose problems.

Each part has the scripts that build it, the faults I broke on purpose, how I found and fixed them, and the real output as evidence. Every ticket is also logged in osTicket.

> **LAB Company** · domain `lab.local` · 10 employees in Finance, HR, Sales and IT

## What's inside

| # | Area | What it shows |
|---|---|---|
| 01 | [Build](01-build/) | VirtualBox VMs built from scripts (unattended Windows install), isolated lab network 10.10.10.0/24 |
| 02 | [Active Directory](02-active-directory/) | Domain controller with DNS and DHCP, OU design, accounts from CSV, AGDLP groups, delegated helpdesk rights, joiner/leaver scripts |
| 03 | [Group Policy and shares](03-group-policy/) | Password and lockout policy, screen lock, USB block, logon banner, department drive mapping, NTFS permissions |
| 05 | [Windows incidents](05-windows-scenarios/) | Locked account, disabled account, expired password, access denied, stale DNS record, onboarding and offboarding |
| 07 | [Linux](07-linux/) | Permissions and groups, a web service down, disk full, locked account, failed cron backup, name resolution |
| 08 | [Ticketing](08-ticketing/) | osTicket service desk: every incident logged with internal note, user reply and closure |
| 09 | [Helpdesk toolkit](09-helpdesk-toolkit/) | PowerShell module: PC health report, step-by-step network test, event log summary, temp cleanup |

## Skills against typical L1/L2 job requirements

| Job ads ask for | Where it is in this lab |
|---|---|
| Active Directory: users, groups, password resets, unlocks | [02](02-active-directory/), [05](05-windows-scenarios/) |
| Group Policy | [03](03-group-policy/) |
| DNS / DHCP / TCP-IP troubleshooting | [02](02-active-directory/), [05](05-windows-scenarios/) scenario 5, [07](07-linux/) LNX-006, [09](09-helpdesk-toolkit/) `Test-NetworkPath` |
| File shares and permissions | [03](03-group-policy/), [05](05-windows-scenarios/) scenario 4, [07](07-linux/) LNX-001 |
| Onboarding / offboarding | [02](02-active-directory/) `New-Starter`, `Remove-Leaver` |
| Ticketing system, SLA, clear communication with users | [08](08-ticketing/) |
| PowerShell scripting | [02](02-active-directory/), [03](03-group-policy/), [09](09-helpdesk-toolkit/) |
| Basic Linux administration | [07](07-linux/) |
| Windows 10/11 client support | [05](05-windows-scenarios/), [09](09-helpdesk-toolkit/) |
| Documentation / knowledge base | every folder's README, written as runbooks |

## Lab layout

```
            Host PC (Windows 11, VirtualBox, WSL2)
                          |
          NAT network "LabNet" 10.10.10.0/24
                |                         |
   DC01  10.10.10.10               WS01  DHCP 10.10.10.100-199
   Windows Server 2022             Windows Server 2022 Desktop*
   AD DS, DNS, DHCP, file shares   domain joined, user PC

   * Windows 11 needs 2 vCPUs, which this host cannot run (see 01-build)

   Ubuntu 24.04 (WSL2): nginx intranet, SSH, cron, osTicket (Apache + MariaDB)
```

## Running it yourself

1. Install VirtualBox and download the free evaluation ISO of Windows Server 2022 (and Windows 11 Enterprise if your host can run a 2-vCPU VM).
2. `01-build/New-LabVM.ps1` creates DC01 and WS01 with an unattended install.
3. On DC01: `01-build/Install-LabDC.ps1`, then `02-active-directory/New-LabOrgStructure.ps1` and `03-group-policy/New-LabPolicies.ps1`.
4. Linux: `sudo bash 07-linux/setup.sh && sudo bash 07-linux/run-all.sh`.
5. Ticketing: `08-ticketing/install-osticket.sh`, `configure-osticket.sh`, `load-tickets.py`, `work-tickets.py`.

Passwords are generated per install and kept in `.lab-secrets.local.json`, which is excluded from the repository.

---
Anselmo Kamata · Kraków · ITIL 4 Foundation · [LinkedIn](https://www.linkedin.com/in/anselmo-baku-kamata-b543b1199) · [Portfolio](https://anselmo-kamata.github.io/)
