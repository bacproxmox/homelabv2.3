#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "cloudflared-service-install"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"

VM=103
TUNNEL_NAME="${CLOUDFLARED_TUNNEL_NAME:-homelabv23}"
WORK="/tmp/hv23-cloudflared-interactive"
rm -rf "$WORK"; mkdir -p "$WORK"

cp "$ROOT_DIR/services/cloudflared/routes.env" "$WORK/routes.env"
cp "$ROOT_DIR/services/cloudflared/api-routes.env" "$WORK/api-routes.env"
cat > "$WORK/install-cloudflared-interactive.sh" <<'REMOTE'
#!/usr/bin/env bash
set -Eeuo pipefail
TUNNEL_NAME="${1:-homelabv23}"
WORK="/tmp/hv23-cloudflared-interactive"

need_cmd(){ command -v "$1" >/dev/null 2>&1 || { echo "❌ Eksik komut: $1"; exit 1; }; }

install_cloudflared() {
  if command -v cloudflared >/dev/null 2>&1; then
    cloudflared --version || true
    return 0
  fi
  apt-get update
  apt-get install -y curl gpg ca-certificates lsb-release jq
  mkdir -p --mode=0755 /usr/share/keyrings
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null
  echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" > /etc/apt/sources.list.d/cloudflared.list
  apt-get update
  apt-get install -y cloudflared
}

build_config() {
  local id="$1" cred="/root/.cloudflared/${id}.json" cfg="/etc/cloudflared/config.yml"
  mkdir -p /etc/cloudflared
  cat > "$cfg" <<CFG
tunnel: ${TUNNEL_NAME}
credentials-file: ${cred}

ingress:
CFG
  while IFS='|' read -r name url host; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    if [[ "$url" == https://192.168.50.100:8006 ]]; then
      cat >> "$cfg" <<CFG
  - hostname: ${host}
    service: ${url}
    originRequest:
      noTLSVerify: true
CFG
    else
      cat >> "$cfg" <<CFG
  - hostname: ${host}
    service: ${url}
CFG
    fi
  done < "$WORK/routes.env"
  while IFS='|' read -r name url host; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    if [[ "$url" == https://192.168.50.100:8006 ]]; then
      cat >> "$cfg" <<CFG
  - hostname: ${host}
    service: ${url}
    originRequest:
      noTLSVerify: true
CFG
    else
      cat >> "$cfg" <<CFG
  - hostname: ${host}
    service: ${url}
CFG
    fi
  done < "$WORK/api-routes.env"
  cat >> "$cfg" <<CFG
  - service: http_status:404
CFG
  chmod 600 "$cfg"
}

route_dns_all() {
  while IFS='|' read -r name url host; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    echo "🌐 DNS route: $host"
    cloudflared tunnel route dns "$TUNNEL_NAME" "$host" || true
  done < "$WORK/routes.env"
  while IFS='|' read -r name url host; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    echo "🌐 DNS route: $host"
    cloudflared tunnel route dns "$TUNNEL_NAME" "$host" || true
  done < "$WORK/api-routes.env"
}

install_cloudflared
need_cmd cloudflared
need_cmd jq
mkdir -p /root/.cloudflared

if [[ ! -f /root/.cloudflared/cert.pem ]]; then
  cat <<LOGIN

🔐 Cloudflared interactive login gerekiyor.
Aşağıda bir URL görünecek:
  1) URL'yi tarayıcıda aç
  2) bacmastercloud.com domainini seç
  3) yetki ver
  4) terminale geri dön

LOGIN
  cloudflared tunnel login
else
  echo "✅ Cloudflared cert mevcut: /root/.cloudflared/cert.pem"
fi

if ! cloudflared tunnel list | awk '{print $2}' | grep -qx "$TUNNEL_NAME"; then
  echo "🚇 Tunnel oluşturuluyor: $TUNNEL_NAME"
  cloudflared tunnel create "$TUNNEL_NAME"
else
  echo "✅ Tunnel mevcut: $TUNNEL_NAME"
fi

TUNNEL_ID="$(cloudflared tunnel list --output json | jq -r --arg name "$TUNNEL_NAME" '.[] | select(.name==$name) | .id' | head -n1)"
[[ -n "$TUNNEL_ID" && "$TUNNEL_ID" != "null" ]] || { echo "❌ Tunnel ID bulunamadı."; exit 1; }
[[ -f "/root/.cloudflared/${TUNNEL_ID}.json" ]] || { echo "❌ Credentials dosyası yok: /root/.cloudflared/${TUNNEL_ID}.json"; exit 1; }

build_config "$TUNNEL_ID"
cloudflared tunnel ingress validate /etc/cloudflared/config.yml
route_dns_all

systemctl stop cloudflared >/dev/null 2>&1 || true
cloudflared service install >/dev/null 2>&1 || true
systemctl enable --now cloudflared
systemctl status cloudflared --no-pager -l || true

echo
cat <<DONE
✅ Cloudflared hazır.
Tunnel: ${TUNNEL_NAME}
Config: /etc/cloudflared/config.yml

Not: Access policy / MFA gibi ayarlar Cloudflare Zero Trust panelinden yapılacak.
DONE
REMOTE
chmod +x "$WORK/install-cloudflared-interactive.sh"

wait_ssh "$VM"
rscp "$WORK" "$VM" "/tmp/"
# -tt kullanıyoruz; çünkü cloudflared tunnel login URL gösterip browser auth bekliyor.
rssh_tty "$VM" "sudo /tmp/hv23-cloudflared-interactive/install-cloudflared-interactive.sh '$TUNNEL_NAME'"
