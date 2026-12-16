# 07 · Linux support lab (Ubuntu 24.04 on WSL2)

Six common L1/L2 Linux tickets, reproduced on purpose and then solved the way I would on a real ticket: confirm the symptom, find the cause, fix it, verify, and leave a note.

| Script | What it does |
|---|---|
| `setup.sh` | Base state: users `anna.nowak`, `piotr.lis`, `maria.silva`, `tomek.it`; groups `finance`, `hr`, `it`; shares in `/srv/shares` (setgid + ACL); nginx intranet page; SSH and cron |
| `scenarios.sh break N` | Reproduces incident N |
| `scenarios.sh fix N` | Runs the diagnosis and fix, printing each command and its output |
| `run-all.sh` | Breaks and fixes all six, saving the real output in [`evidence/`](evidence/) |

Run it yourself: `sudo bash setup.sh && sudo bash run-all.sh`

## Tickets

### LNX-001 · "I can't save the monthly report to the Finance folder"
- **Symptom:** `touch: cannot touch '/srv/shares/finance/report.xlsx': Permission denied`
- **Diagnosis:** `id piotr.lis` shows he is not in `finance`. The folder is `drwxrws---` owned by group `finance`, so only members can write.
- **Fix:** `usermod -aG finance piotr.lis` (with `-a`, so his other groups are kept). The user logs out and in again to pick up the new group.
- **Check:** the file is created and inherits group `finance` because of the setgid bit.
- Evidence: [scenario-1.txt](evidence/scenario-1.txt)

### LNX-002 · "The intranet is down"
- **Symptom:** HTTP 000, connection refused. `systemctl is-active nginx` → `failed`.
- **Diagnosis:** `journalctl -u nginx` and `nginx -t` point to `/etc/nginx/sites-enabled/default:23`: a missing `;` after a recent edit.
- **Fix:** correct the line, run `nginx -t` **before** restarting, then `systemctl restart nginx`.
- **Check:** service `active`, page returns `Status: OK`.
- **Prevention:** always run `nginx -t` before a reload, and keep config changes in a change record.
- Evidence: [scenario-2.txt](evidence/scenario-2.txt)

### LNX-003 · "Server is running out of disk space"
- **Diagnosis:** `df -h` and then `du -xh /var/log --max-depth=2 | sort -rh` find a 3 GB `legacyapp/app.log`.
- **Fix:** truncate the live log with `: > file` (the app keeps its handle; `rm` would not free the space while the file is open) and add a `logrotate` rule (daily, 7 copies, compressed, 100 MB max).
- **Check:** used space back from 4.6G to 1.6G; `logrotate -d` validates the rule.
- Evidence: [scenario-3.txt](evidence/scenario-3.txt)

### LNX-004 · "My account is locked"
- **Diagnosis:** `passwd -S maria.silva` shows status `L` (locked).
- **Fix:** after confirming the user's identity, `passwd -u` to unlock and `chage -d 0` so she must set a new password at the next login.
- **Check:** status `P` (usable password), password change forced.
- Evidence: [scenario-4.txt](evidence/scenario-4.txt)

### LNX-005 · "The nightly backup isn't running"
- **Diagnosis:** the cron line calls `backup.sh` without a full path (cron has a minimal `PATH`), and the script is not executable (`-rw-r--r--`). There is no log to check.
- **Fix:** `chmod 750`, full path in `/etc/cron.d/nightly-backup`, and output redirected to `/var/log/backup.log`.
- **Check:** manual run creates `/tmp/finance-YYYY-MM-DD.tgz`.
- Evidence: [scenario-5.txt](evidence/scenario-5.txt)

### LNX-006 · "intranet.lab.local doesn't open, but the server is up"
- **Diagnosis:** `getent hosts` resolves the name to `10.10.10.250`, a stale static entry in `/etc/hosts` that overrides DNS.
- **Fix:** correct the entry (in a real network: remove it and let DNS answer).
- **Check:** the name resolves to the right address and the page loads.
- Evidence: [scenario-6.txt](evidence/scenario-6.txt)

## Commands used
`id` `usermod` `getfacl/setfacl` `ls -l` `systemctl` `journalctl` `nginx -t` `curl` `df` `du` `logrotate` `passwd -S/-u` `chage` `crontab /etc/cron.d` `getent hosts` `ip addr`
