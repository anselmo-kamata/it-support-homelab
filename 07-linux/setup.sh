#!/usr/bin/env bash
# Linux support lab: base state (Ubuntu 24.04 on WSL2, systemd enabled).
# Creates the "company" users, groups, shared folder and an internal web page.
set -euo pipefail

apt-get install -y -qq nginx openssh-server dnsutils acl cron tree >/dev/null

# Users and groups
for g in finance hr it; do getent group "$g" >/dev/null || groupadd "$g"; done
make_user() { id "$1" &>/dev/null || useradd -m -s /bin/bash -c "$2" -G "$3" "$1"; }
make_user anna.nowak  "Anna Nowak (Finance)"  finance
make_user piotr.lis   "Piotr Lis (Finance)"   finance
make_user maria.silva "Maria Silva (HR)"      hr
make_user tomek.it    "Tomek (IT support)"    it,sudo

# Department share with setgid so new files keep the group
install -d -m 2770 -o root -g finance /srv/shares/finance
install -d -m 2770 -o root -g hr      /srv/shares/hr
setfacl -m g:it:rx /srv/shares/finance /srv/shares/hr

# Internal intranet page
cat > /var/www/html/index.html <<'EOF'
<h1>LAB intranet</h1><p>Status: OK</p>
EOF
systemctl enable --now nginx ssh cron >/dev/null 2>&1
echo "Base state ready"
