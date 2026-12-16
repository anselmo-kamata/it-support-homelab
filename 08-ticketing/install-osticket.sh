#!/usr/bin/env bash
# osTicket 1.18 on Ubuntu (Apache on port 8080, because nginx already serves the intranet on 80).
# Usage: sudo DBPASS='...' bash install-osticket.sh
set -euo pipefail
: "${DBPASS:?set DBPASS}"
VER=v1.18.5

sed -i 's/^Listen 80$/Listen 8080/' /etc/apache2/ports.conf
sed -i 's/<VirtualHost \*:80>/<VirtualHost *:8080>/' /etc/apache2/sites-available/000-default.conf
mkdir -p /var/www/osticket
if [ ! -f /var/www/osticket/upload/main.inc.php ]; then
  curl -sL -o /tmp/osticket.zip "https://github.com/osTicket/osTicket/releases/download/$VER/osTicket-$VER.zip"
  unzip -oq /tmp/osticket.zip -d /var/www/osticket
  cp /var/www/osticket/upload/include/ost-sampleconfig.php /var/www/osticket/upload/include/ost-config.php
  chmod 0666 /var/www/osticket/upload/include/ost-config.php
fi
cat > /etc/apache2/sites-available/osticket.conf <<'EOF'
Alias /helpdesk /var/www/osticket/upload
<Directory /var/www/osticket/upload>
  AllowOverride All
  Require all granted
</Directory>
EOF
a2ensite -q osticket
chown -R www-data:www-data /var/www/osticket
mysql -e "CREATE DATABASE IF NOT EXISTS osticket; CREATE USER IF NOT EXISTS 'osticket'@'localhost' IDENTIFIED BY '$DBPASS'; GRANT ALL ON osticket.* TO 'osticket'@'localhost'; FLUSH PRIVILEGES;"
systemctl restart apache2
systemctl is-active apache2
curl -s -o /dev/null -w "setup page HTTP %{http_code}\n" http://localhost:8080/helpdesk/setup/
