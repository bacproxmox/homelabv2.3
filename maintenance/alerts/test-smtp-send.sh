#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../utils/env-loader.sh"
source "$SCRIPT_DIR/../../utils/logging.sh"
start_log "test-smtp-send"
load_all_env

SERVICE="${1:-nextcloud}"
PASS_VAR=""
case "$SERVICE" in
  nextcloud) PASS_VAR="ZOHO_NEXTCLOUD_APP_PASS" ;;
  immich) PASS_VAR="ZOHO_IMMICH_APP_PASS" ;;
  jellyseerr) PASS_VAR="ZOHO_JELLYSEERR_APP_PASS" ;;
  uptime-kuma|uptime) PASS_VAR="ZOHO_UPTIME_KUMA_APP_PASS" ;;
  truenas) PASS_VAR="ZOHO_TRUENAS_APP_PASS" ;;
  *) echo "Kullanım: $0 {nextcloud|immich|jellyseerr|uptime-kuma|truenas}"; exit 1 ;;
esac

APP_PASS="${!PASS_VAR:-}"
if [[ -z "$APP_PASS" ]]; then
  echo "❌ $PASS_VAR boş. /root/homelab-secrets/smtp.env içinde kontrol et."
  exit 1
fi

SERVICE="$SERVICE" APP_PASS="$APP_PASS" SMTP_HOST="${SMTP_HOST:-smtp.zoho.com}" SMTP_PORT="${SMTP_PORT:-587}" SMTP_FROM="${SMTP_FROM:-admin@bacmastercloud.com}" SMTP_TEST_TO="${SMTP_TEST_TO:-admin@bacmastercloud.com}" python3 - <<PY
import smtplib, ssl, os
from email.message import EmailMessage
service=os.environ.get('SERVICE','${SERVICE}')
host=os.environ.get('SMTP_HOST','smtp.zoho.com')
port=int(os.environ.get('SMTP_PORT','587'))
user=os.environ.get('SMTP_FROM','admin@bacmastercloud.com')
password=os.environ.get('APP_PASS')
to=os.environ.get('SMTP_TEST_TO','admin@bacmastercloud.com')
msg=EmailMessage()
msg['From']=user
msg['To']=to
msg['Subject']=f'Homelab v2.3 SMTP test - {service}'
msg.set_content(f'Homelab v2.3 SMTP test başarılı. Service profile: {service}')
with smtplib.SMTP(host, port, timeout=20) as s:
    s.ehlo()
    s.starttls(context=ssl.create_default_context())
    s.login(user, password)
    s.send_message(msg)
print(f'✅ Test mail gönderildi: {to} / profile={service}')
PY
