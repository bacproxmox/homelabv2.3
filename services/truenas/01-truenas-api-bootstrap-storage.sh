#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../utils/env-loader.sh"
source "$SCRIPT_DIR/../../utils/logging.sh"
source "$SCRIPT_DIR/../../utils/state.sh"
source "$SCRIPT_DIR/../../utils/env-write.sh"
start_log "truenas-api-bootstrap-storage"
load_all_env

TRUENAS_HOST="${TRUENAS_HOST:-192.168.50.101}"
TRUENAS_URL="${TRUENAS_URL:-http://${TRUENAS_HOST}}"
TRUENAS_ENV="$SECRETS_DIR/truenas.env"

ask_secret_once() { local var="$1" prompt="$2" value=""; read -r -s -p "$prompt: " value; echo; printf -v "$var" "%s" "$value"; }

if [[ -f "$TRUENAS_ENV" ]]; then
  # shellcheck disable=SC1090
  source "$TRUENAS_ENV"
fi

if [[ -z "${TRUENAS_API_KEY:-}" ]]; then
  echo "🔑 TrueNAS API key bulunamadı. TrueNAS UI > API Keys kısmından oluştur."
  ask_secret_once TRUENAS_API_KEY "TrueNAS API key"
  {
    write_env_header
    write_env_line TRUENAS_HOST "$TRUENAS_HOST"
    write_env_line TRUENAS_URL "$TRUENAS_URL"
    write_env_line TRUENAS_API_KEY "$TRUENAS_API_KEY"
  } > "$TRUENAS_ENV"
  chmod 600 "$TRUENAS_ENV"
fi

api() {
  local method="$1" path="$2" data="${3:-}"
  if [[ -n "$data" ]]; then
    curl -fsS -X "$method" "$TRUENAS_URL/api/v2.0/$path" \
      -H "Authorization: Bearer $TRUENAS_API_KEY" \
      -H "Content-Type: application/json" \
      --data "$data"
  else
    curl -fsS -X "$method" "$TRUENAS_URL/api/v2.0/$path" \
      -H "Authorization: Bearer $TRUENAS_API_KEY"
  fi
}

api_test() {
  api GET system/info >/dev/null || { echo "❌ TrueNAS API erişimi başarısız: $TRUENAS_URL"; exit 1; }
}

urlencode() { python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"; }
exists_dataset() { local id; id="$(urlencode "$1")"; api GET "pool/dataset/id/${id}" >/dev/null 2>&1; }

create_dataset() {
  local name="$1" share_type="${2:-GENERIC}"
  if exists_dataset "$name"; then echo "✅ Dataset mevcut: $name"; return 0; fi
  echo "📁 Dataset oluşturuluyor: $name"
  api POST pool/dataset "$(jq -cn --arg name "$name" --arg st "$share_type" '{name:$name,share_type:$st}')" >/dev/null
}

nfs_exists_for_path() {
  local path="$1"
  api GET sharing/nfs | jq -e --arg p "$path" '.[] | select(.paths[]? == $p)' >/dev/null 2>&1
}

create_nfs() {
  local path="$1" comment="$2"
  if nfs_exists_for_path "$path"; then echo "✅ NFS share mevcut: $path"; return 0; fi
  echo "🌐 NFS share oluşturuluyor: $path"
  api POST sharing/nfs "$(jq -cn --arg p "$path" --arg c "$comment" '{paths:[$p],comment:$c,enabled:true,mapall_user:"media",mapall_group:"media"}')" >/dev/null
}

smb_exists() {
  local name="$1"
  api GET sharing/smb | jq -e --arg n "$name" '.[] | select(.name == $n)' >/dev/null 2>&1
}

create_smb() {
  local name="$1" path="$2"
  if smb_exists "$name"; then echo "✅ SMB share mevcut: $name"; return 0; fi
  echo "🪟 SMB share oluşturuluyor: $name -> $path"
  api POST sharing/smb "$(jq -cn --arg n "$name" --arg p "$path" '{name:$n,path:$p,purpose:"NO_PRESET",enabled:true}')" >/dev/null
}

user_exists() {
  local username="$1"
  api GET user | jq -e --arg u "$username" '.[] | select(.username == $u)' >/dev/null 2>&1
}

group_exists() {
  local group="$1"
  api GET group | jq -e --arg g "$group" '.[] | select(.group == $g)' >/dev/null 2>&1
}

create_group() {
  local name="$1" gid="$2"
  if group_exists "$name"; then echo "✅ TrueNAS group mevcut: $name"; return 0; fi
  echo "👥 TrueNAS group oluşturuluyor: $name"
  api POST group "$(jq -cn --arg g "$name" --argjson gid "$gid" '{name:$g,gid:$gid,smb:false}')" >/dev/null
}

create_user() {
  local name="$1" uid="$2" group="$3" pass="$4" home="/nonexistent"
  if user_exists "$name"; then echo "✅ TrueNAS user mevcut: $name"; return 0; fi
  echo "👤 TrueNAS user oluşturuluyor: $name"
  api POST user "$(jq -cn --arg u "$name" --argjson uid "$uid" --arg g "$group" --arg p "$pass" --arg h "$home" '{username:$u,full_name:$u,uid:$uid,group_create:false,group:$g,password:$p,home:$h,shell:"/usr/sbin/nologin",smb:true}')" >/dev/null || {
    echo "⚠️ User API oluşturma başarısız olabilir. TrueNAS sürümünde payload farklıysa manuel kullanıcı oluştur: $name / UID $uid"
  }
}

api_test

create_group "media" "${MEDIA_GID:-1000}"
create_group "bacmaster" "${BACMASTER_GID:-1100}"
create_group "tulumba" "${TULUMBA_GID:-1200}"

create_user "${MEDIA_USER:-media}" "${MEDIA_UID:-1000}" "media" "${MEDIA_PASS}"
create_user "${BACMASTER_USER:-bacmaster}" "${BACMASTER_UID:-1100}" "bacmaster" "${BACMASTER_PASS}"
create_user "${TULUMBA_USER:-tulumba}" "${TULUMBA_UID:-1200}" "tulumba" "${TULUMBA_PASS}"

create_dataset "tank/media" "SMB"
create_dataset "tank/media/downloads" "SMB"
create_dataset "tank/media/downloads/torrents" "SMB"
create_dataset "tank/media/movies" "SMB"
create_dataset "tank/media/series" "SMB"
create_dataset "tank/photos" "SMB"
create_dataset "tank/photos/immich-upload" "SMB"
create_dataset "private/photos" "SMB"
create_dataset "private/documents" "SMB"

create_nfs "/mnt/tank/media" "Homelab media"
create_nfs "/mnt/tank/photos" "Homelab photos / Immich upload root"
create_nfs "/mnt/private/photos" "Private external photos"
create_nfs "/mnt/private/documents" "Private documents"

create_smb "media" "/mnt/tank/media"
create_smb "photos" "/mnt/tank/photos"
create_smb "private-photos" "/mnt/private/photos"
create_smb "private-documents" "/mnt/private/documents"

api POST service/start "$(jq -cn '{service:"nfs"}')" >/dev/null 2>&1 || true
api PUT service/id/nfs "$(jq -cn '{enable:true}')" >/dev/null 2>&1 || true
api POST service/start "$(jq -cn '{service:"cifs"}')" >/dev/null 2>&1 || true
api PUT service/id/cifs "$(jq -cn '{enable:true}')" >/dev/null 2>&1 || true

state_set truenas_storage_bootstrapped true
state_set truenas_storage_bootstrapped_at "$(date -Is)"

echo
cat <<NOTE
✅ TrueNAS dataset/share bootstrap tamamlandı.

ÖNEMLİ ACL NOTU:
TrueNAS API payloadları sürüme göre değişebildiği için ACL reset işlemini şimdilik bozucu otomasyon yapmıyor.
TrueNAS UI'da şu datasetlerde media kullanıcısına yazma izni ver:
- /mnt/tank/media
- /mnt/tank/photos
- /mnt/tank/photos/immich-upload
- /mnt/private/photos
NOTE
