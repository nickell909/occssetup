#!/bin/bash
#==============================#
# Variable ====================#
#==============================#

EMAIL="mail@mail.com"
HOST="hostname.com"
SECRET="camouflage_secret"      # Секретная строка, которую клиент передаёт в параметре ?...
USERNAME="client_username"

# Обновление системы
apt update -y && apt upgrade -y

# Установка ocserv, если не установлен
if command -v ocserv >/dev/null 2>&1; then
    echo "ocserv already installed"
else
    echo "Install ocserv"
    apt install -y ocserv
fi

# Установка certbot, если не установлен
if command -v certbot >/dev/null 2>&1; then
    echo "certbot already installed"
else
    echo "Install certbot"
    apt install -y certbot
fi

# Резервное копирование оригинального конфига
cp /etc/ocserv/ocserv.conf{,.bak}

echo "###########################################"
echo "Укажите e-mail: "
read EMAIL
echo "###########################################"
echo "Укажите домен хоста: "
read HOST
echo "###########################################"
echo "Укажите секрет, который будет указываться в качестве параметра при подключении: "
read SECRET
echo "###########################################"
echo "Укажите имя пользователя: "
read USERNAME
echo "###########################################"

# Получение сертификата Let's Encrypt
certbot certonly --standalone --post-hook "service ocserv restart" \
    --preferred-challenges http --agree-tos --email "${EMAIL}" -d "${HOST}"
    
# Создание нового конфигурационного файла (перезапись)
CONFIG="$(cat << EOF
auth = "plain[passwd=/etc/ocserv/passwd]"
tcp-port = 443
udp-port = 443
run-as-user = ocserv
run-as-group = ocserv
socket-file = /run/ocserv-socket
chroot-dir = /var/lib/ocserv
server-cert = /etc/letsencrypt/live/${HOST}/fullchain.pem
server-key = /etc/letsencrypt/live/${HOST}/privkey.pem
isolate-workers = true
max-clients = 16
max-same-clients = 2
rate-limit-ms = 100
server-stats-reset-time = 604800
keepalive = 32400
dpd = 90
mobile-dpd = 1800
switch-to-tcp-timeout = 25
try-mtu-discovery = false
cert-user-oid = 0.9.2342.19200300.100.1.1
tls-priorities = "NORMAL:%SERVER_PRECEDENCE:%COMPAT:-VERS-SSL3.0:-VERS-TLS1.0:-VERS-TLS1.1:-VERS-TLS1.3"
auth-timeout = 240
min-reauth-time = 300
max-ban-score = 80
ban-reset-time = 1200
cookie-timeout = 300
deny-roaming = false
rekey-time = 172800
rekey-method = ssl
use-occtl = true
pid-file = /run/ocserv.pid
log-level = 1
device = vpns
predictable-ips = true
default-domain = ${HOST}
ipv4-network = 192.168.100.1
ipv4-netmask = 255.255.255.0
dns = 192.168.10.11
dns = 192.168.10.12
split-dns = ${HOST}
ping-leases = false
route = 192.168.10.0/255.255.255.0
route = 192.168.11.0/255.255.255.0
cisco-client-compat = true
dtls-legacy = true
client-bypass-protocol = false

camouflage = true
camouflage_secret = "${SECRET}"
camouflage_realm = "Restricted Content"
EOF
)"

echo "$CONFIG" > /etc/ocserv/ocserv.conf

# Создание пользователя
echo "Set password for user ${USERNAME}"
ocpasswd -c /etc/ocserv/passwd "${USERNAME}"

# Перезапуск сервиса
service ocserv restart

# Настройка sysctl (IP forwarding, отключение IPv6, BBR)
echo "#forwarding" | tee -a /etc/sysctl.d/99-xtune.conf
echo "net.ipv4.ip_forward = 1" | tee -a /etc/sysctl.d/99-xtune.conf
sysctl -p /etc/sysctl.d/99-xtune.conf

echo "#disable IPv6" | tee -a /etc/sysctl.d/99-xtune.conf
echo "net.ipv6.conf.all.disable_ipv6 = 1" | tee -a /etc/sysctl.d/99-xtune.conf
echo "net.ipv6.conf.default.disable_ipv6 = 1" | tee -a /etc/sysctl.d/99-xtune.conf
echo "net.ipv6.conf.lo.disable_ipv6 = 1" | tee -a /etc/sysctl.d/99-xtune.conf
sysctl -p /etc/sysctl.d/99-xtune.conf

echo "#tune TCP" | tee -a /etc/sysctl.d/99-xtune.conf
echo "net.core.default_qdisc=fq" | tee -a /etc/sysctl.d/99-xtune.conf
echo "net.ipv4.tcp_congestion_control=bbr" | tee -a /etc/sysctl.d/99-xtune.conf
sysctl -p /etc/sysctl.d/99-xtune.conf

# Правило iptables для NAT (предполагается интерфейс eth0)
iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE

# Для сохранения iptables рекомендуется установить iptables-persistent
# apt install -y iptables-persistent && netfilter-persistent save
