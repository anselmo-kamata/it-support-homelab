# 09 · Helpdesk toolkit (PowerShell)

A small module with the checks I run first when a user calls with "my PC is slow" or "I have no internet". Each function returns objects, so the output can go into a ticket, a CSV or an HTML report.

```powershell
Import-Module .\HelpdeskToolkit.psm1
Get-PCHealthReport -HtmlPath .\pc-health.html   # OS, uptime, CPU/RAM, disks, pending reboot, Defender + warnings
Test-NetworkPath                                 # adapter -> IP -> gateway -> DNS -> HTTPS, stops at the first failure
Get-RecentErrors -Hours 24 -Top 10               # System/Application errors grouped by source and event ID
Clear-UserTemp -OlderThanDays 7 -WhatIf          # preview, then run without -WhatIf
```

| Function | Ticket it answers | Why it is built this way |
|---|---|---|
| `Get-PCHealthReport` | "My computer is slow" | Uptime, a pending reboot or a full disk explain most of these calls. The warnings say what to tell the user. |
| `Test-NetworkPath` | "No internet" | Goes up the layers in order, so the first FAIL is the place to look: APIPA (169.254.x.x) means DHCP; gateway fails means local network; DNS fails means name resolution, not the connection. |
| `Get-RecentErrors` | "It keeps crashing" | Grouping by source and ID shows the repeated error instead of a wall of events. |
| `Clear-UserTemp` | "Disk is full" | `SupportsShouldProcess`, so `-WhatIf` shows what would go before anything is deleted. |

Real run on my own PC: [`evidence/toolkit-run.txt`](evidence/toolkit-run.txt) and [`evidence/pc-health.html`](evidence/pc-health.html).
What that run showed: the C: drive was low on space (3% free), so the next step would be `Clear-UserTemp` and moving large folders. The event log also had an unexpected shutdown (Event 6008 / Kernel-Power 41), which on a user's PC is worth asking about: power loss, forced power-off or a crash.
