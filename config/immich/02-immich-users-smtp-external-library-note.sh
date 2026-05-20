#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "immich-users-smtp-external-library"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"
source "$ROOT_DIR/utils/env-write.sh"

load_env_file "$SECRETS_DIR/immich.env"
load_env_file "$SECRETS_DIR/smtp.env"

if [[ -z "${IMMICH_API_KEY:-}" ]]; then
  cat <<'NOTE'
⚠️ IMMICH_API_KEY yok.

Immich API ve external library ayarları sürümden sürüme değişebiliyor.
Güvenli yol:
1) http://192.168.50.106:2283 adresinde admin hesabı oluştur:
   admin@bacmastercloud.com / bacmaster_pass
2) Account Settings > API Keys bölümünden key oluştur
3) Proxmox shell:
   cat > /root/homelab-secrets/immich.env <<'ENV'
IMMICH_API_KEY='BURAYA_KEY'
ENV
   chmod 600 /root/homelab-secrets/immich.env
4) Bu scripti tekrar çalıştır.

Bu script storage mount doğrulamasını otomatik yapar; private/photos external library sadece
cinarburhan1601@gmail.com için tanımlanacak şekilde not ve klasör hazırlığını yapar.
NOTE
fi

TMP="$(mktemp -d)"
{
  write_env_header
  write_env_line IMMICH_API_KEY "${IMMICH_API_KEY:-}"
  write_env_line IMMICH_SMTP_PASS "${ZOHO_IMMICH_APP_PASS:-}"
  write_env_line SMTP_HOST "${SMTP_HOST:-smtp.zoho.com}"
  write_env_line SMTP_PORT "${SMTP_PORT:-587}"
  write_env_line SMTP_FROM "${SMTP_FROM:-admin@bacmastercloud.com}"
} > "$TMP/immich-config.env"

cat > "$TMP/immich-config.sh" <<'REMOTE'
#!/usr/bin/env bash
set -Eeuo pipefail
mkdir -p /mnt/photos/immich-upload /mnt/private-photos /opt/homelab/immich
echo "🔎 Immich upload mount:"
df -h /mnt/photos/immich-upload || true
echo
echo "🔎 Private photos mount:"
df -h /mnt/private-photos || true

if ! mountpoint -q /mnt/photos/immich-upload; then
  echo "⚠️ /mnt/photos/immich-upload mountpoint değil. TrueNAS NFS/fstab kontrol edilmeli."
else
  echo "✅ Immich upload TrueNAS mount gibi görünüyor."
fi

if [[ -n "${IMMICH_API_KEY:-}" ]]; then
  for _ in $(seq 1 80); do curl -fsS http://127.0.0.1:2283/api/server/ping >/dev/null 2>&1 && break; sleep 3; done
  echo "ℹ️ IMMICH_API_KEY mevcut. API ping deneniyor..."
  curl -fsS -H "x-api-key: $IMMICH_API_KEY" http://127.0.0.1:2283/api/server/about >/dev/null \
    && echo "✅ Immich API key çalışıyor" || echo "⚠️ Immich API key doğrulanamadı"
else
  echo "ℹ️ IMMICH_API_KEY olmadığı için kullanıcı/SMTP/external library API config atlandı."
fi

cat > /opt/homelab/immich/PRIVATE_LIBRARY_POLICY.txt <<'POLICY'
Homelab v2.3 Immich policy:
- Main upload path: /mnt/photos/immich-upload -> TrueNAS /mnt/tank/photos/immich-upload
- Private external library path: /mnt/private-photos -> TrueNAS private/photos
- Private library owner/visible user: cinarburhan1601@gmail.com only
POLICY
echo "✅ Immich policy note yazıldı: /opt/homelab/immich/PRIVATE_LIBRARY_POLICY.txt"
REMOTE
chmod +x "$TMP/immich-config.sh"
rscp "$TMP/immich-config.sh" 106 /tmp/hv23-immich-config.sh
rscp "$TMP/immich-config.env" 106 /tmp/hv23-immich-config.env
rssh 106 "sudo bash -c 'set -a; source /tmp/hv23-immich-config.env; set +a; bash /tmp/hv23-immich-config.sh; rm -f /tmp/hv23-immich-config.env'"
rm -rf "$TMP"
