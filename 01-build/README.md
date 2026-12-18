# 01 · Building the lab

Everything is created from scripts, so the lab can be rebuilt from nothing.

| Script | What it does |
|---|---|
| [`New-LabVM.ps1`](New-LabVM.ps1) | Creates a VirtualBox VM (UEFI, TPM 2.0 for Windows 11, SATA disk on D:), joins it to the NAT network `LabNet` 10.10.10.0/24 and starts an unattended Windows install with Guest Additions |
| [`templates/win_eval_unattended.xml`](templates/win_eval_unattended.xml) | Answer file template. VirtualBox's own template writes an empty product key, which Microsoft's evaluation media rejects ("Windows cannot find the Microsoft Software License Terms"); this copy leaves the key out |
| [`Complete-LabVM.ps1`](Complete-LabVM.ps1) | Run once setup has finished: ejects the install ISO and answer disk and sets the VM to boot from its own disk only |
| [`Install-LabDC.ps1`](Install-LabDC.ps1) | Static IP 10.10.10.10, AD DS + DNS + DHCP roles, new forest `lab.local`, then (after the reboot) DNS forwarders, DHCP authorisation and scope |
| [`Invoke-InLab.ps1`](Invoke-InLab.ps1) | Runs PowerShell inside a VM from the host through Guest Additions: copies the repository in as a zip, runs the command, returns the output. Lab passwords go in as process environment variables only |

## Problems I hit building it

| Problem | Cause | Fix |
|---|---|---|
| VM stuck at the UEFI screen | 2 vCPUs on a host with Hyper-V/VBS active | 1 vCPU for the lab VMs |
| Setup stopped: "cannot find the Microsoft Software License Terms" | Empty `<ProductKey>` in the generated answer file | Own answer file template without the key |
| `Install-WindowsFeature`: "You do not have adequate user rights" | The local admin account runs with a filtered token under UAC when started remotely | Run setup steps as the built-in Administrator (full token) |
| Guest commands: "execution service is not ready" | Guest Additions installed but not started | One reboot after the first install |
| Windows 11 24H2 setup: "This PC doesn't currently meet Windows 11 system requirements" | Windows 11 needs 2 CPU cores, and 2 vCPUs hang on this host; the new 24H2 setup ignores the LabConfig bypass keys | WS01 runs Windows Server 2022 with Desktop Experience as the user PC. Domain join, Group Policy, drive mapping and the client-side checks work the same way |
| After the host restarted, both VMs installed Windows again and wiped the domain | The unattended answer disk was still attached; on a cold start the UEFI firmware booted it and setup repartitioned the disk | `Complete-LabVM.ps1` removes the install media after setup. The evidence in this repository was captured before the wipe |
| Rebuilding DC01 after the wipe: the VM crashed during heavy work (event 41 / 6008, no clean shutdown), then froze on the restart | Started after the host PC restarted; the same VM worked the day before. Changing the paravirtualisation provider did not help, so the cause is on the host | Open. `Install-ADDSForest` now uses `-NoRebootOnCompletion` so the restart can be done as a full power off and on |
| Host C: drive nearly full | The Linux lab's virtual disk grew during the disk-full scenario | Moved the WSL distribution to D: (`wsl --manage --move`) |

## Host

Windows 11 Home, i5-10600K, 16 GB RAM, VirtualBox 7.2, WSL2 Ubuntu 24.04. VMs and ISOs on D:\homelab.
