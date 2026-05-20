#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="${REPO_URL:-https://github.com/bacproxmox/homelabv2.3.git}"
INSTALL_DIR="${INSTALL_DIR:-/root/homelabv2.3}"
BRANCH="${BRANCH:-main}"
BOOTSTRAP_MARKER="/root/.homelabv2.3-bootstrap-reboot-done"

export HOMELAB_VERSION="2.3.0"
export DEBIAN_FRONTEND=noninteractive

if [[ "$(id -u)" -ne 0 ]]; then
  echo "❌ Root olarak çalıştırmalısın."
  exit 1
fi

echo "========================================="
echo " Homelab v2.3 - Bootstrap"
echo " Proxmox Subscription Prep + Repo Clone"
echo "========================================="

echo
echo "[1/10] Disabling Proxmox Enterprise repositories..."

for f in \
  /etc/apt/sources.list.d/pve-enterprise.list \
  /etc/apt/sources.list.d/ceph.list
do
  if [[ -f "$f" ]]; then
    cp "$f" "$f.backup.$(date +%Y%m%d-%H%M%S)" || true
    sed -i 's|^[[:space:]]*deb |# deb |g' "$f" || true
    echo "Disabled: $f"
  fi
done

for f in \
  /etc/apt/sources.list.d/pve-enterprise.sources \
  /etc/apt/sources.list.d/ceph.sources
do
  if [[ -f "$f" ]]; then
    cp "$f" "$f.backup.$(date +%Y%m%d-%H%M%S)" || true
    sed -i 's|^Enabled:.*|Enabled: no|g' "$f" || true

    if ! grep -q '^Enabled:' "$f"; then
      echo "Enabled: no" >> "$f"
    fi

    echo "Disabled: $f"
  fi
done

echo
echo "[2/10] Adding Proxmox no-subscription repository..."
cat > /etc/apt/sources.list.d/pve-no-subscription.list <<'EOF'
deb http://download.proxmox.com/debian/pve trixie pve-no-subscription
EOF

echo
echo "[3/10] Cleaning apt cache..."
apt clean
rm -rf /var/lib/apt/lists/*

echo
echo "[4/10] Updating package lists..."
apt update

echo
echo "[5/10] Installing base packages..."
apt install -y \
  curl wget git sudo nano jq unzip net-tools htop ifupdown2 \
  ca-certificates gnupg lsb-release python3 dos2unix rsync sshpass \
  openssh-client openssh-server iputils-ping dnsutils tar gzip

echo
echo "[6/10] Upgrading system..."
apt -y dist-upgrade

echo
echo "[7/10] Removing Proxmox no-subscription popup..."
PVE_JS="/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js"
if [[ -f "$PVE_JS" ]]; then
  cp "$PVE_JS" "$PVE_JS.backup.$(date +%Y%m%d-%H%M%S)" || true
  sed -i.bak "s/Ext.Msg.show({/void({/g" "$PVE_JS" || true
  systemctl restart pveproxy || true
  echo "Popup patch attempted."
else
  echo "Warning: $PVE_JS not found, skipping popup patch."
fi

echo
echo "[8/10] Final apt check..."
apt update

echo
echo "[9/10] Cloning/updating Homelab repo..."
if [[ -d "$INSTALL_DIR/.git" ]]; then
  cd "$INSTALL_DIR"
  git fetch origin "$BRANCH"
  git reset --hard "origin/$BRANCH"
else
  rm -rf "$INSTALL_DIR"
  git clone -b "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
  cd "$INSTALL_DIR"
fi

find "$INSTALL_DIR" -type f -name "*.sh" -exec dos2unix {} \; >/dev/null 2>&1 || true
find "$INSTALL_DIR" -type f -name "*.sh" -exec chmod +x {} \;

if [[ -f /var/run/reboot-required && ! -f "$BOOTSTRAP_MARKER" ]]; then
  touch "$BOOTSTRAP_MARKER"
  echo
  echo "⚠️ Reboot gerekli. Sistem yeniden başlatılıyor."
  echo "Reboot sonrası aynı komutu tekrar çalıştır:"
  echo "bash <(curl -fsSL https://raw.githubusercontent.com/bacproxmox/homelabv2.3/main/bootstrap.sh)"
  reboot
fi

echo
echo "[10/10] Starting Homelab v2.3 menu..."
bash "$INSTALL_DIR/menu/install-menu.sh"
