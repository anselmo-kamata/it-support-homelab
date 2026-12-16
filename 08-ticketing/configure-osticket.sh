#!/usr/bin/env bash
# Runs the osTicket web installer non-interactively, then locks the config file and removes /setup.
# Usage: sudo DBPASS=... ADMINPASS=... bash configure-osticket.sh
set -euo pipefail
: "${DBPASS:?}"; : "${ADMINPASS:?}"
BASE=http://localhost:8080/helpdesk
JAR=$(mktemp)
curl -s -c "$JAR" -b "$JAR" "$BASE/setup/install.php" -o /dev/null
curl -s -c "$JAR" -b "$JAR" -o /tmp/ost-install.html -w "install POST HTTP %{http_code}\n" \
  --data-urlencode "s=install" \
  --data-urlencode "name=LAB Company IT Service Desk" \
  --data-urlencode "email=helpdesk@lab.local" \
  --data-urlencode "lang_id=en_US" \
  --data-urlencode "helpdesk_url=$BASE/" \
  --data-urlencode "timezone=Europe/Warsaw" \
  --data-urlencode "fname=Anselmo" --data-urlencode "lname=Kamata" \
  --data-urlencode "admin_email=it.admin@lab.local" \
  --data-urlencode "username=akamata" \
  --data-urlencode "passwd=$ADMINPASS" --data-urlencode "passwd2=$ADMINPASS" \
  --data-urlencode "prefix=ost_" --data-urlencode "dbhost=localhost" \
  --data-urlencode "dbname=osticket" --data-urlencode "dbuser=osticket" --data-urlencode "dbpass=$DBPASS" \
  "$BASE/setup/install.php"
if ! grep -q -i "Congratulations" /tmp/ost-install.html; then
  grep -o -i -E "error[^<]{0,120}" /tmp/ost-install.html | head -5; exit 1
fi
echo "osTicket installed"
chmod 0644 /var/www/osticket/upload/include/ost-config.php
rm -rf /var/www/osticket/upload/setup
curl -s -o /dev/null -w "staff login HTTP %{http_code}\n" "$BASE/scp/login.php"
