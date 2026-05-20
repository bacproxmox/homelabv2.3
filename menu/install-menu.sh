#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$ROOT_DIR/utils/env-loader.sh"
source "$ROOT_DIR/utils/logging.sh"
start_log "install-menu"
run() { echo; echo "▶️ $*"; bash "$ROOT_DIR/$1"; }
while true; do
  clear || true
  cat <<'MENU'
=========================================
 Homelab v2.3.1 - Install Menu
=========================================
1) Bootstrap secrets/env
2) Create Proxmox users
3) Install TrueNAS VM 101
4) Install all VMs except TrueNAS
5) Install selected VM
6) Prepare all Docker hosts
7) Install core services
8) Configure / repair basics
9) Phase 3 service configuration
10) Phase 4 TrueNAS / Chia / SMTP
11) Maintenance menu
12) Exit
MENU
  read -r -p "Seçim: " choice
  case "$choice" in
    1) run bootstrap/00-bootstrap-secrets.sh ;;
    2) run bootstrap/01-create-proxmox-users.sh ;;
    3) run vm/101-truenas-vm-install.sh ;;
    4)
      run vm/102-docker-arr-vm-install.sh
      run vm/103-network-vm-install.sh
      run vm/104-nextcloud-vm-install.sh
      run vm/105-homeassistant-vm-install.sh
      run vm/106-media-ai-vm-install.sh
      run vm/107-chia-farmer-vm-install.sh
      ;;
    5)
      echo "101 TrueNAS | 102 ARR | 103 Network | 104 Nextcloud | 105 HA | 106 Media-AI | 107 Chia"
      read -r -p "VMID: " vmid
      case "$vmid" in
        101) run vm/101-truenas-vm-install.sh ;;
        102) run vm/102-docker-arr-vm-install.sh ;;
        103) run vm/103-network-vm-install.sh ;;
        104) run vm/104-nextcloud-vm-install.sh ;;
        105) run vm/105-homeassistant-vm-install.sh ;;
        106) run vm/106-media-ai-vm-install.sh ;;
        107) run vm/107-chia-farmer-vm-install.sh ;;
        *) echo "Geçersiz VMID"; sleep 2 ;;
      esac
      ;;
    6) run services/common/01-prepare-all-docker-hosts.sh ;;
    7)
      run services/arr/01-arr-service-install.sh
      run services/jellyseerr/01-jellyseerr-service-install.sh
      run services/uptime-kuma/01-uptime-kuma-service-install.sh
      run services/nextcloud/01-nextcloud-service-install.sh
      run services/jellyfin/01-jellyfin-service-install.sh
      run services/immich/01-immich-service-install.sh
      run services/ollama/01-ollama-openwebui-service-install.sh
      run services/lidarr/01-lidarr-service-install.sh
      run services/homeassistant/01-homeassistant-service-install.sh
      run services/cloudflared/01-cloudflared-service-install.sh
      ;;
    8)
      run config/nextcloud/01-nextcloud-local-and-cloudflare-fix.sh
      run config/immich/01-immich-storage-verify.sh
      run services/cloudflared/02-generate-ingress-config-reference.sh
      ;;
    9)
      run config/arr/00-export-arr-api-keys.sh
      run config/arr/01-configure-arr-basics.sh
      run config/prowlarr/01-add-canonical-indexers.sh
      run config/jellyfin/01-jellyfin-libraries-and-users.sh
      run config/jellyseerr/01-jellyseerr-config-readiness.sh
      run config/nextcloud/02-nextcloud-smtp-google-and-users.sh
      run config/immich/02-immich-users-smtp-external-library-note.sh
      run config/ollama/01-openwebui-models-and-admin-note.sh
      ;;
    10)
      run services/truenas/01-truenas-api-bootstrap-storage.sh
      run config/smtp/01-write-service-smtp-reference.sh
      run config/uptime-kuma/01-uptime-kuma-smtp-note.sh
      run services/chia/01-chia-farmer-service-install.sh
      ;;
    11) bash "$ROOT_DIR/menu/maintenance-menu.sh" ;;
    12) exit 0 ;;
    *) echo "Geçersiz seçim"; sleep 2 ;;
  esac
  read -r -p "Devam için Enter..." _
done
