#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "config-menu"

run(){ echo; echo "▶️ $*"; bash "$ROOT_DIR/$1"; }

while true; do
  clear || true
  cat <<'MENU'
=========================================
 Homelab v2.3 - Config Menu
=========================================
1) Export ARR API keys
2) Configure ARR basics
3) Add Prowlarr canonical indexers
4) Configure Jellyfin libraries/users
5) Jellyseerr readiness
6) Nextcloud SMTP/Google/users/local fix
7) Immich storage/users/SMTP/external-library helper
8) Ollama/OpenWebUI model check
9) SMTP reference + tests helper
10) Uptime Kuma SMTP note
11) Run all config scripts
12) Exit
MENU
  read -r -p "Seçim: " choice
  case "$choice" in
    1) run config/arr/00-export-arr-api-keys.sh ;;
    2) run config/arr/01-configure-arr-basics.sh ;;
    3) run config/prowlarr/01-add-canonical-indexers.sh ;;
    4) run config/jellyfin/01-jellyfin-libraries-and-users.sh ;;
    5) run config/jellyseerr/01-jellyseerr-config-readiness.sh ;;
    6) run config/nextcloud/02-nextcloud-smtp-google-and-users.sh ;;
    7) run config/immich/02-immich-users-smtp-external-library-note.sh ;;
    8) run config/ollama/01-openwebui-models-and-admin-note.sh ;;
    9) run config/smtp/01-write-service-smtp-reference.sh ;;
    10) run config/uptime-kuma/01-uptime-kuma-smtp-note.sh ;;
    11)
      run config/arr/00-export-arr-api-keys.sh
      run config/arr/01-configure-arr-basics.sh
      run config/prowlarr/01-add-canonical-indexers.sh
      run config/jellyfin/01-jellyfin-libraries-and-users.sh
      run config/jellyseerr/01-jellyseerr-config-readiness.sh
      run config/nextcloud/02-nextcloud-smtp-google-and-users.sh
      run config/immich/02-immich-users-smtp-external-library-note.sh
      run config/ollama/01-openwebui-models-and-admin-note.sh
      run config/smtp/01-write-service-smtp-reference.sh
      run config/uptime-kuma/01-uptime-kuma-smtp-note.sh
      ;;
    12) exit 0 ;;
    *) echo "Geçersiz seçim"; sleep 2 ;;
  esac
  read -r -p "Devam için Enter..." _
done
