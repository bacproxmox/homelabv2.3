#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "jellyseerr-readiness"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"

TMP="$(mktemp -d)"
cat > "$TMP/jellyseerr-readiness.sh" <<'EOS'
#!/usr/bin/env bash
set -Eeuo pipefail
echo "🔎 Jellyseerr container:"
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}' | grep -E 'hb-jellyseerr|NAMES' || true
echo
for _ in $(seq 1 80); do curl -fsS http://127.0.0.1:5055/api/v1/status >/dev/null 2>&1 && break; sleep 3; done
curl -fsS http://127.0.0.1:5055/api/v1/status || true
cat > /opt/homelab/jellyseerr/JELLYSEERR_POLICY.txt <<'POLICY'
Homelab v2.3 Jellyseerr policy:
- Jellyseerr runs on VM102:5055
- Public hostname: bacneyplus.bacmastercloud.com
- API hostname: bacneyplus-api.bacmastercloud.com
- Media server: Jellyfin at http://192.168.50.106:8096
- Admin target user: bacmaster
- Radarr target: http://radarr:7878
- Sonarr target: http://sonarr:8989
If first-run API changes, complete initial Jellyfin login once, then rerun ARR/Jellyfin health checks.
POLICY
echo "✅ Jellyseerr readiness/policy yazıldı"
EOS
chmod +x "$TMP/jellyseerr-readiness.sh"
rscp "$TMP/jellyseerr-readiness.sh" 102 /tmp/hv23-jellyseerr-readiness.sh
rssh 102 "sudo bash /tmp/hv23-jellyseerr-readiness.sh"
rm -rf "$TMP"
