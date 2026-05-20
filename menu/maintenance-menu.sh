#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "maintenance-menu"
run(){ echo; echo "▶️ $*"; bash "$ROOT_DIR/$1"; }
while true; do
  clear || true
  cat <<'MENU'
=========================================
 Homelab v2.3 - Maintenance Menu
=========================================
1) Full health check
2) Full service audit
3) VM resource audit
4) Collect support bundle
5) Test SMTP profile
6) Docker cleanup
7) Repair Docker permissions
8) Repair NFS mounts
9) Resize/repair VM106 + VM107 resources
10) Reset Ubuntu VM to Ubuntu-only
11) Show state
12) Exit
MENU
  read -r -p "Seçim: " choice
  case "$choice" in
    1) run maintenance/health/full-health-check.sh ;;
    2) run maintenance/health/full-service-audit.sh ;;
    3) run maintenance/health/vm-resource-audit.sh ;;
    4) run maintenance/logs/collect-support-bundle.sh ;;
    5)
      read -r -p "Profile [nextcloud|immich|jellyseerr|uptime-kuma|truenas]: " profile
      bash "$ROOT_DIR/maintenance/alerts/test-smtp-send.sh" "${profile:-nextcloud}"
      ;;
    6) run maintenance/cleanup/docker-cleanup.sh ;;
    7) run maintenance/repair/fix-docker-permissions.sh ;;
    8) run maintenance/repair/repair-nfs-mounts.sh ;;
    9) run maintenance/repair/vm/resize-vm106-vm107.sh ;;
    10)
      read -r -p "VMID [102-107]: " vmid
      bash "$ROOT_DIR/maintenance/reset/vm/reset-vm-to-ubuntu-only.sh" "$vmid"
      ;;
    11) run maintenance/state/show-state.sh ;;
    12) exit 0 ;;
    *) echo "Geçersiz seçim"; sleep 2 ;;
  esac
  read -r -p "Devam için Enter..." _
done
