#!/usr/bin/env bash
# Break/fix scenarios for the Linux support lab.
# Usage: scenarios.sh break <n>   -> reproduces the incident
#        scenarios.sh fix <n>     -> runs the documented diagnosis and fix, printing every command
set -uo pipefail
run() { echo "\$ $*"; eval "$@" 2>&1 | sed 's/^/  /'; echo; }

break_1() { # Finance user cannot save to the team share
  usermod -G "" piotr.lis
}
fix_1() {
  run "sudo -u piotr.lis touch /srv/shares/finance/report.xlsx"
  run "id piotr.lis"
  run "ls -ld /srv/shares/finance"
  run "getfacl -p /srv/shares/finance"
  run "usermod -aG finance piotr.lis"
  run "id piotr.lis"
  run "sudo -u piotr.lis touch /srv/shares/finance/report.xlsx && ls -l /srv/shares/finance/report.xlsx"
}

break_2() { # Intranet down after a config change
  sed -i 's/listen 80 default_server;/listen 80 default_server/' /etc/nginx/sites-available/default
  systemctl restart nginx 2>/dev/null || true
}
fix_2() {
  run "curl -s -o /dev/null -w '%{http_code}' http://localhost || echo ' connection failed'"
  run "systemctl is-active nginx"
  run "journalctl -u nginx --no-pager -n 5"
  run "nginx -t"
  run "sed -i 's/listen 80 default_server$/listen 80 default_server;/' /etc/nginx/sites-available/default"
  run "nginx -t"
  run "systemctl restart nginx && systemctl is-active nginx"
  run "curl -s http://localhost"
}

break_3() { # Disk filling up because of a runaway log
  mkdir -p /var/log/legacyapp
  fallocate -l 3G /var/log/legacyapp/app.log
}
fix_3() {
  run "df -h /"
  run "du -xh /var/log --max-depth=2 2>/dev/null | sort -rh | head -5"
  run "ls -lh /var/log/legacyapp/"
  run ": > /var/log/legacyapp/app.log"
  run "printf '/var/log/legacyapp/*.log {\n  daily\n  rotate 7\n  compress\n  maxsize 100M\n  missingok\n  notifempty\n  copytruncate\n}\n' > /etc/logrotate.d/legacyapp"
  run "logrotate -d /etc/logrotate.d/legacyapp 2>&1 | tail -3"
  run "df -h /"
}

break_4() { # User account locked after password attempts
  echo 'maria.silva:Temp-Pass-2026' | chpasswd
  passwd -l maria.silva >/dev/null
}
fix_4() {
  run "passwd -S maria.silva"
  run "chage -l maria.silva | head -4"
  run "passwd -u maria.silva"
  run "chage -d 0 maria.silva   # forces a new password at next login"
  run "passwd -S maria.silva"
}

break_5() { # Nightly backup job never runs
  echo '0 2 * * * root backup.sh' > /etc/cron.d/nightly-backup
  printf '#!/bin/bash\ntar -czf /tmp/finance-$(date +%%F).tgz /srv/shares/finance\n' > /usr/local/sbin/backup.sh
}
fix_5() {
  run "cat /etc/cron.d/nightly-backup"
  run "ls -l /usr/local/sbin/backup.sh"
  run "grep -i cron /var/log/syslog 2>/dev/null | tail -3 || journalctl -u cron --no-pager -n 3"
  run "chmod 750 /usr/local/sbin/backup.sh"
  run "echo '0 2 * * * root /usr/local/sbin/backup.sh >> /var/log/backup.log 2>&1' > /etc/cron.d/nightly-backup"
  run "/usr/local/sbin/backup.sh && ls -lh /tmp/finance-*.tgz"
}

break_6() { # Users cannot reach the intranet by name
  sed -i '/intranet.lab.local/d' /etc/hosts
  echo '10.10.10.250 intranet.lab.local' >> /etc/hosts
}
fix_6() {
  run "curl -s -m 3 http://intranet.lab.local || echo 'timeout'"
  run "getent hosts intranet.lab.local"
  run "grep intranet /etc/hosts"
  run "ip -4 addr show lo | grep inet"
  run "sed -i 's/^10.10.10.250 intranet.lab.local/127.0.0.1 intranet.lab.local/' /etc/hosts"
  run "getent hosts intranet.lab.local"
  run "curl -s http://intranet.lab.local"
}

"$1_$2"
