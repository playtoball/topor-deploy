#!/usr/bin/env bash
# TOPOR VPN — установка Marzban + Xray со всеми протоколами.
# Запуск: bash install-vpn.sh
set -uo pipefail

LOG=/root/iv.log
exec > >(tee -a "$LOG") 2>&1
echo "=== TOPOR VPN install start: $(date -u) ==="

export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get install -y docker.io docker-compose-v2 curl openssl ufw ca-certificates jq

systemctl enable --now docker

mkdir -p /opt/marzban /var/lib/marzban
cd /opt/marzban

echo "--- pulling marzban image"
docker pull gozargah/marzban:latest

echo "--- generating reality keys"
KEYS=$(docker run --rm --entrypoint xray gozargah/marzban:latest x25519 2>/dev/null)
PRIV=$(printf '%s\n' "$KEYS" | awk -F': ' '/[Pp]rivate/{print $NF}' | tr -d ' ')
PUB=$(printf '%s\n' "$KEYS" | awk -F': ' '/[Pp]ublic/{print $NF}' | tr -d ' ')
echo "privateKey=$PRIV"
echo "publicKey=$PUB"

if [ -z "$PRIV" ] || [ -z "$PUB" ]; then
  echo "FATAL: could not generate reality keys"
  exit 1
fi

echo "--- generating self-signed certificate for egubernews.ru"
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout /var/lib/marzban/key.pem -out /var/lib/marzban/cert.pem \
  -subj "/CN=egubernews.ru" >/dev/null 2>&1

ADMIN_PASS=$(openssl rand -base64 12 | tr -d '/+=' | cut -c1-12)
SS_PASS=$(openssl rand -base64 12 | tr -d '/+=' | cut -c1-12)

cat > /opt/marzban/.env <<ENVEOF
UVICORN_HOST=0.0.0.0
UVICORN_PORT=8000
XRAY_JSON=/code/xray_config.json
SQLALCHEMY_DATABASE_URL=sqlite:////var/lib/marzban/db.sqlite3
ENVEOF

cat > /opt/marzban/xray_config.json <<XRAYEOF
{
  "log": {"loglevel": "warning"},
  "api": {"services": ["HandlerService", "LoggerService", "StatsService"], "tag": "api"},
  "stats": {},
  "policy": {
    "levels": {"0": {"statsUserUplink": true, "statsUserDownlink": true}},
    "system": {
      "statsInboundUplink": true,
      "statsInboundDownlink": true,
      "statsOutboundUplink": true,
      "statsOutboundDownlink": true
    }
  },
  "inbounds": [
    {
      "tag": "VLESS_REALITY_8444",
      "listen": "0.0.0.0",
      "port": 8444,
      "protocol": "vless",
      "settings": {"clients": [], "decryption": "none"},
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "www.samsung.com:443",
          "xver": 0,
          "serverNames": ["www.samsung.com"],
          "privateKey": "$PRIV",
          "shortIds": ["", "6ba85179e30d4fc2"]
        }
      },
      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}
    },
    {
      "tag": "VLESS_WS_8443",
      "listen": "0.0.0.0",
      "port": 8443,
      "protocol": "vless",
      "settings": {"clients": [], "decryption": "none"},
      "streamSettings": {
        "network": "ws",
        "security": "tls",
        "tlsSettings": {
          "certificates": [{"certificateFile": "/var/lib/marzban/cert.pem", "keyFile": "/var/lib/marzban/key.pem"}]
        },
        "wsSettings": {"path": "/eg8f3k2vpn"}
      },
      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}
    },
    {
      "tag": "VMESS_WS_2053",
      "listen": "0.0.0.0",
      "port": 2053,
      "protocol": "vmess",
      "settings": {"clients": []},
      "streamSettings": {
        "network": "ws",
        "security": "tls",
        "tlsSettings": {
          "certificates": [{"certificateFile": "/var/lib/marzban/cert.pem", "keyFile": "/var/lib/marzban/key.pem"}]
        },
        "wsSettings": {"path": "/vm8f3k2"}
      },
      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}
    },
    {
      "tag": "TROJAN_WS_2087",
      "listen": "0.0.0.0",
      "port": 2087,
      "protocol": "trojan",
      "settings": {"clients": []},
      "streamSettings": {
        "network": "ws",
        "security": "tls",
        "tlsSettings": {
          "certificates": [{"certificateFile": "/var/lib/marzban/cert.pem", "keyFile": "/var/lib/marzban/key.pem"}]
        },
        "wsSettings": {"path": "/tr8f3k2"}
      },
      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}
    },
    {
      "tag": "SHADOWSOCKS_8446",
      "listen": "0.0.0.0",
      "port": 8446,
      "protocol": "shadowsocks",
      "settings": {"method": "chacha20-ietf-poly1305", "password": "$SS_PASS", "network": "tcp,udp"},
      "streamSettings": {"network": "tcp"}
    }
  ],
  "outbounds": [
    {"protocol": "freedom", "tag": "direct"},
    {"protocol": "blackhole", "tag": "blocked"}
  ],
  "routing": {
    "rules": [
      {"type": "field", "inboundTag": ["api"], "outboundTag": "api"},
      {"type": "field", "protocol": ["bittorrent"], "outboundTag": "blocked"}
    ]
  }
}
XRAYEOF

cat > /opt/marzban/docker-compose.yml <<'COMPOSEEOF'
services:
  marzban:
    image: gozargah/marzban:latest
    restart: always
    network_mode: host
    env_file: .env
    volumes:
      - /var/lib/marzban:/var/lib/marzban
      - /opt/marzban/xray_config.json:/code/xray_config.json
COMPOSEEOF

echo "--- starting marzban"
cd /opt/marzban && docker compose up -d

echo "--- waiting for marzban"
for i in $(seq 1 30); do
  if curl -sf -o /dev/null http://127.0.0.1:8000/ ; then break; fi
  sleep 3
done

echo "--- creating admin"
docker compose exec -T marzban marzban cli admin create --sudo -u admin -p "$ADMIN_PASS" || \
docker compose exec -T marzban marzban cli admin create --sudo --username admin --password "$ADMIN_PASS" || \
echo "WARN: admin creation failed"

echo "--- firewall"
ufw allow 22/tcp
ufw allow 8000/tcp
ufw allow 8443/tcp
ufw allow 8444/tcp
ufw allow 2053/tcp
ufw allow 2087/tcp
ufw allow 8446/tcp
ufw --force enable

cat > /root/credentials.txt <<CREDEOF
Marzban panel: http://45.89.106.84:8000
login: admin
password: $ADMIN_PASS
Reality public key: $PUB
Shadowsocks password: $SS_PASS
WS path (VLESS): /eg8f3k2vpn
VMess path: /vm8f3k2
Trojan path: /tr8f3k2
CREDEOF
chmod 600 /root/credentials.txt

echo "--- listening ports"
ss -ltnp | grep -E ':(8000|8443|8444|2053|2087|8446)' || echo "no listeners yet"

echo "--- container status"
docker compose ps

echo "=== TOPOR VPN install finished: $(date -u) ==="
