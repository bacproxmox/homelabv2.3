#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "prowlarr-add-indexers"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"

TMP="$(mktemp -d)"
cat > "$TMP/add-indexers.sh" <<'EOS'
#!/usr/bin/env bash
set -Eeuo pipefail
command -v curl >/dev/null || { echo "curl yok"; exit 1; }
command -v jq >/dev/null || { echo "jq yok"; exit 1; }

KEY="$(sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' /opt/homelab/arr/config/prowlarr/config.xml 2>/dev/null | head -n1 || true)"
[[ -n "$KEY" ]] || { echo "❌ Prowlarr API key bulunamadı"; exit 1; }

BASE="http://127.0.0.1:9696"
for _ in $(seq 1 80); do curl -fsS "$BASE/ping" >/dev/null 2>&1 && break; sleep 3; done

add_indexer(){
  local definition="$1" use_flare="${2:-false}"
  local display="$definition"
  echo "▶️ Indexer: $display"

  if curl -fsS -H "X-Api-Key: $KEY" "$BASE/api/v1/indexer" \
      | jq -e --arg d "$definition" '.[] | select((.definitionName // .name // "" | ascii_downcase)==($d|ascii_downcase))' >/dev/null; then
    echo "✅ Zaten var: $display"
    return 0
  fi

  schema="$(curl -fsS -H "X-Api-Key: $KEY" "$BASE/api/v1/indexer/schema" \
    | jq --arg d "$definition" '[.[] | select((.definitionName // .name // .implementationName // "" | ascii_downcase) == ($d|ascii_downcase))] | .[0]')"

  if [[ -z "$schema" || "$schema" == "null" ]]; then
    # fallback: contains search for Cardigann definitions
    schema="$(curl -fsS -H "X-Api-Key: $KEY" "$BASE/api/v1/indexer/schema" \
      | jq --arg d "$definition" '[.[] | select((.definitionName // .name // .implementationName // "" | ascii_downcase) | contains($d|ascii_downcase))] | .[0]')"
  fi

  [[ -n "$schema" && "$schema" != "null" ]] || { echo "⚠️ Schema bulunamadı, atlandı: $display"; return 0; }

  payload="$(echo "$schema" | jq --arg name "$display" '
    .name=$name
    | .enable=true
    | .appProfileId=1
    | .priority=25
    | .fields |= map(
        if .name=="baseUrl" and (.value==null or .value=="") then .value=""
        else . end
      )
  ')"

  if [[ "$use_flare" == "true" ]]; then
    # Try to enable FlareSolverr through fields when Prowlarr definition supports it.
    payload="$(echo "$payload" | jq '
      .fields |= map(
        if (.name|ascii_downcase)=="flaresolverrurl" then .value="http://flaresolverr:8191"
        elif (.name|ascii_downcase)=="usesflaresolverr" then .value=true
        else . end
      )
    ')"
  fi

  if curl -fsS -X POST -H "X-Api-Key: $KEY" -H "Content-Type: application/json" --data "$payload" "$BASE/api/v1/indexer" >/dev/null; then
    echo "✅ Eklendi: $display"
  else
    echo "⚠️ Eklenemedi: $display"
  fi
}

# Canonical v2.3 list
for idx in bangumi-moe knaben limetorrents magnetcat nyaasi thepiratebay torrentdownloads uindex; do
  add_indexer "$idx" false
done
for idx in kickasstorrents-ws eztv; do
  add_indexer "$idx" true
done
EOS
chmod +x "$TMP/add-indexers.sh"
rscp "$TMP/add-indexers.sh" 102 /tmp/hv23-add-prowlarr-indexers.sh
rssh 102 "sudo bash /tmp/hv23-add-prowlarr-indexers.sh"
rm -rf "$TMP"
