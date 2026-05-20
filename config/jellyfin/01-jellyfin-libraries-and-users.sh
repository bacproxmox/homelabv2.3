#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "jellyfin-libraries-users"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"
source "$ROOT_DIR/utils/env-write.sh"

load_env_file "$SECRETS_DIR/jellyfin.env"
if [[ -z "${JELLYFIN_API_KEY:-}" ]]; then
  cat <<'NOTE'
⚠️ JELLYFIN_API_KEY yok.

İlk kurulumda:
1) http://192.168.50.106:8096
2) bacmaster admin hesabını oluştur
3) Dashboard > API Keys > yeni key oluştur
4) Proxmox shell'de:
   cat > /root/homelab-secrets/jellyfin.env <<'ENV'
JELLYFIN_API_KEY='BURAYA_KEY'
ENV
   chmod 600 /root/homelab-secrets/jellyfin.env

Sonra bu scripti tekrar çalıştır.
NOTE
  exit 0
fi

TMP="$(mktemp -d)"
{
  write_env_header
  write_env_line JELLYFIN_API_KEY "$JELLYFIN_API_KEY"
  write_env_line BACMASTER_PASS "${BACMASTER_PASS:-}"
  write_env_line TULUMBA_PASS "${TULUMBA_PASS:-}"
  write_env_line ATLON_PASS "${ATLON_PASS:-}"
  write_env_line ELIFEZEL_PASS "${ELIFEZEL_PASS:-}"
} > "$TMP/jellyfin-config.env"

cat > "$TMP/jellyfin-config.sh" <<'REMOTE'
#!/usr/bin/env bash
set -Eeuo pipefail
KEY="${JELLYFIN_API_KEY:?JELLYFIN_API_KEY eksik}"
BASE="http://127.0.0.1:8096"
command -v curl >/dev/null || exit 1
command -v jq >/dev/null || exit 1
for _ in $(seq 1 80); do curl -fsS "$BASE/System/Info/Public" >/dev/null 2>&1 && break; sleep 3; done

jf_get(){ curl -fsS -H "X-Emby-Token: $KEY" "$BASE$1"; }
jf_post(){ curl -fsS -X POST -H "X-Emby-Token: $KEY" -H "Content-Type: application/json" --data "${2:-{}}" "$BASE$1"; }
urlenc(){ python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$1"; }

add_library(){
  local name="$1" type="$2" path="$3"
  if jf_get "/Library/VirtualFolders" | jq -e --arg n "$name" '.[] | select(.Name==$n)' >/dev/null; then
    echo "✅ Jellyfin library zaten var: $name"
    return 0
  fi
  payload="$(jq -n --arg name "$name" --arg type "$type" --arg path "$path" '{Name:$name, CollectionType:$type, Paths:[$path], LibraryOptions:{EnableRealtimeMonitor:true}}')"
  jf_post "/Library/VirtualFolders?name=$(urlenc "$name")&collectionType=$type" "$payload" >/dev/null \
    && echo "✅ Jellyfin library eklendi: $name" || echo "⚠️ Library eklenemedi: $name"
}

create_user(){
  local user="$1" pass="$2" admin="$3"
  [[ -n "$pass" ]] || { echo "⚠️ $user şifresi boş, atlandı"; return 0; }
  if jf_get "/Users" | jq -e --arg n "$user" '.[] | select(.Name==$n)' >/dev/null; then
    echo "✅ Jellyfin user zaten var: $user"
    return 0
  fi
  payload="$(jq -n --arg Name "$user" --arg Password "$pass" '{Name:$Name, Password:$Password}')"
  new="$(jf_post "/Users/New" "$payload" || true)"
  id="$(echo "$new" | jq -r '.Id // empty')"
  if [[ -n "$id" && "$admin" == "true" ]]; then
    policy="$(jf_get "/Users/$id/Policy" | jq '.IsAdministrator=true')"
    jf_post "/Users/$id/Policy" "$policy" >/dev/null || true
  fi
  echo "✅ Jellyfin user denendi: $user"
}

add_library "Filmler" "movies" "/data/movies"
add_library "Diziler" "tvshows" "/data/series"
create_user "bacmaster" "${BACMASTER_PASS:-}" true
create_user "tulumba" "${TULUMBA_PASS:-}" true
create_user "atlon" "${ATLON_PASS:-}" false
create_user "elifezel" "${ELIFEZEL_PASS:-}" false
REMOTE
chmod +x "$TMP/jellyfin-config.sh"
rscp "$TMP/jellyfin-config.sh" 106 /tmp/hv23-jellyfin-config.sh
rscp "$TMP/jellyfin-config.env" 106 /tmp/hv23-jellyfin-config.env
rssh 106 "sudo bash -c 'set -a; source /tmp/hv23-jellyfin-config.env; set +a; bash /tmp/hv23-jellyfin-config.sh; rm -f /tmp/hv23-jellyfin-config.env'"
rm -rf "$TMP"
