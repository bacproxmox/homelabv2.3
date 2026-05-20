#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../utils/env-loader.sh"
source "$SCRIPT_DIR/../utils/logging.sh"
start_log "vm-101-truenas"
require_root
load_all_env

VMID="101"
VMNAME="truenas"
STORAGE="${VM_STORAGE:-nvme-vm}"
ISO_DIR="/var/lib/vz/template/iso"
TRUENAS_DOWNLOAD_PAGE="https://www.truenas.com/download/"
TRUENAS_CODENAME="${TRUENAS_CODENAME:-Goldeye}"
TRUENAS_VM_RAM="${TRUENAS_VM_RAM:-32768}"
TRUENAS_OS_DISK="${TRUENAS_OS_DISK:-64}"

# Güvenli varsayılanlar: NVMe asla TrueNAS passthrough değildir.
DISK_TANK_DEFAULT="${TRUENAS_TANK_DISK:-/dev/disk/by-id/ata-TOSHIBA_MG10ACA20TE_4580A0BSF4MJ}"
DISK_PRIVATE_DEFAULT="${TRUENAS_PRIVATE_DISK:-/dev/disk/by-id/ata-ST4000VX007_Z1Z5KNAT}"

need_cmd() { command -v "$1" >/dev/null 2>&1 || { echo "❌ Eksik komut: $1"; exit 1; }; }

show_disk_table() {
  echo
  echo "Mevcut diskler:"
  lsblk -o NAME,SIZE,TYPE,MODEL,SERIAL,TRAN | sed 's/^/  /'
  echo
  echo "ATA by-id listesi:"
  find /dev/disk/by-id -maxdepth 1 -type l \
    \( -name 'ata-*' -o -name 'wwn-*' \) \
    -printf '  %p -> ' -exec readlink -f {} \; 2>/dev/null | sort || true
  echo
}

is_nvme_path() {
  local p="$1" real=""
  [[ "$p" == *nvme* ]] && return 0
  real="$(readlink -f "$p" 2>/dev/null || true)"
  [[ "$real" == /dev/nvme* ]]
}

require_existing_storage() {
  if ! pvesm status | awk 'NR>1 {print $1}' | grep -qx "$STORAGE"; then
    cat <<ERR
❌ Proxmox storage bulunamadı: $STORAGE

Bu script artık NVMe disk seçmez, silmez veya ZFS pool oluşturmaz.
Çünkü nvme-vm Proxmox VM storage'dır ve TrueNAS passthrough değildir.

Önce Proxmox tarafında VM storage hazır olmalı:
  - örn. Datacenter > Storage içinde '$STORAGE'
  - veya mevcut v2.2 storage hazırlama mantığıyla oluşturulmuş olmalı

Mevcut storage listesi:
$(pvesm status || true)
ERR
    exit 1
  fi
}

resolve_passthrough_disk() {
  local label="$1" default_path="$2" value=""
  echo "$label varsayılanı: $default_path"
  if [[ -e "$default_path" ]] && ! is_nvme_path "$default_path"; then
    printf '%s' "$default_path"
    return 0
  fi

  echo "⚠️ Varsayılan yol bulunamadı veya NVMe olduğu için reddedildi: $default_path" >&2
  show_disk_table >&2
  while true; do
    read -r -p "$label için /dev/disk/by-id/... yolunu yapıştır: " value
    [[ -e "$value" ]] || { echo "❌ Bulunamadı: $value"; continue; }
    if is_nvme_path "$value"; then
      echo "❌ REDDEDİLDİ: NVMe disk TrueNAS'a passthrough edilemez. Bu disk VM storage için ayrıldı."
      continue
    fi
    printf '%s' "$value"
    return 0
  done
}

cat <<HEADER

🧊 Homelab v2.3.1 - TrueNAS VM 101 oluşturma
Storage              : $STORAGE
ÖNEMLİ               : NVMe seçilmeyecek, silinmeyecek, passthrough edilmeyecek.
TrueNAS passthrough  : sadece 20TB tank + 4TB private SATA diskleri

HEADER

apt update
apt install -y curl wget ca-certificates grep gawk coreutils gdisk
for c in curl wget awk grep sort qm pvesm; do need_cmd "$c"; done
require_existing_storage

DISK_TANK="$(resolve_passthrough_disk "20TB tank disk" "$DISK_TANK_DEFAULT")"
DISK_PRIVATE="$(resolve_passthrough_disk "4TB private disk" "$DISK_PRIVATE_DEFAULT")"

if [[ "$DISK_TANK" == "$DISK_PRIVATE" ]]; then
  echo "❌ Tank ve private disk aynı olamaz."
  exit 1
fi

if is_nvme_path "$DISK_TANK" || is_nvme_path "$DISK_PRIVATE"; then
  echo "❌ Güvenlik blokajı: TrueNAS passthrough disklerinden biri NVMe görünüyor. İşlem durduruldu."
  exit 1
fi

if ! qm status "$VMID" >/dev/null 2>&1; then
  cat <<WARN
⚠️ TrueNAS VM oluşturulacak ve SADECE şu diskler passthrough edilecek:
  Tank/private : $DISK_TANK
  Private      : $DISK_PRIVATE

ASLA passthrough edilmeyen: NVMe / $STORAGE VM storage.
WARN
  read -r -p "Devam etmek için YES yaz: " ok
  [[ "$ok" == "YES" ]] || { echo "İptal."; exit 1; }
fi

LATEST_VERSION="$(curl -fsSL "$TRUENAS_DOWNLOAD_PAGE" | grep -Eo '[0-9]{2}\.[0-9]{2}\.[0-9]+(\.[0-9]+)?(-[A-Za-z0-9.]+)?' | grep -v -Ei 'BETA|RC|ALPHA|NIGHTLY|MASTER' | sort -V | tail -n 1 || true)"
[[ -n "$LATEST_VERSION" ]] || { echo "❌ TrueNAS stable sürümü otomatik bulunamadı."; exit 1; }
ISO_FILE="TrueNAS-SCALE-${LATEST_VERSION}.iso"
LOCAL_ISO="$ISO_DIR/$ISO_FILE"
PVE_ISO="local:iso/$ISO_FILE"
LATEST_ISO_URL="https://download.sys.truenas.net/TrueNAS-SCALE-${TRUENAS_CODENAME}/${LATEST_VERSION}/TrueNAS-SCALE-${LATEST_VERSION}.iso"
mkdir -p "$ISO_DIR"
[[ -f "$LOCAL_ISO" ]] || wget -O "$LOCAL_ISO" "$LATEST_ISO_URL"

if qm status "$VMID" >/dev/null 2>&1; then
  echo "✅ VM $VMID zaten var, oluşturma atlandı."
else
  qm create "$VMID" --name "$VMNAME" --memory "$TRUENAS_VM_RAM" --cores 4 --cpu host --machine q35 --bios ovmf --scsihw virtio-scsi-single --net0 virtio,bridge=vmbr0 --onboot 1 --balloon 0 --vga vmware
  qm set "$VMID" --efidisk0 "$STORAGE":1,format=raw,efitype=4m
  qm set "$VMID" --scsi0 "$STORAGE":"$TRUENAS_OS_DISK",discard=on,ssd=1,iothread=1
  qm set "$VMID" --ide2 "$PVE_ISO",media=cdrom
  qm set "$VMID" --boot order=ide2
  qm set "$VMID" --scsi1 "$DISK_TANK",serial=TANK20TB
  qm set "$VMID" --scsi2 "$DISK_PRIVATE",serial=PRIVATE4TB
fi

qm config "$VMID"
cat <<NEXT

✅ TrueNAS VM 101 hazır.

Manuel adımlar:
1) qm start 101
2) Console > installer içinde SADECE ${TRUENAS_OS_DISK}GB OS diskini seç
3) Kurulum bitince:
   qm stop 101
   qm set 101 --ide2 none
   qm set 101 --boot order=scsi0
   qm start 101
4) TrueNAS IP: 192.168.50.101
5) Pool oluştur: tank + private
6) API key oluştur, sonra:
   bash services/truenas/01-truenas-api-bootstrap-storage.sh
NEXT
