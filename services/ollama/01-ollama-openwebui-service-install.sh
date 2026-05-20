#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "ollama-openwebui-install"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"
VM=106; WORK=/tmp/hv23-ollama; rm -rf "$WORK"; mkdir -p "$WORK"
source "$ROOT_DIR/utils/env-write.sh"
WEBUI_SECRET_KEY="$(openssl rand -hex 32 2>/dev/null || date +%s%N)"
{
  write_env_header
  write_env_line TZ "${TZ:-Europe/Istanbul}"
  write_env_line WEBUI_SECRET_KEY "$WEBUI_SECRET_KEY"
  write_env_line OPENWEBUI_ADMIN_EMAIL "${OPENWEBUI_ADMIN_EMAIL:-admin@bacmastercloud.com}"
  write_env_line OPENWEBUI_ADMIN_PASS "${OPENWEBUI_ADMIN_PASS:-${BACMASTER_PASS:-}}"
} > "$WORK/.env"
cat > "$WORK/docker-compose.yml" <<'EOF'
networks:
  homelab:
    external: true
services:
  ollama:
    image: ollama/ollama:latest
    container_name: hb-ollama
    restart: unless-stopped
    networks: [homelab]
    environment:
      - TZ=${TZ}
    volumes:
      - ./ollama:/root/.ollama
    ports:
      - "11434:11434"
    devices:
      - /dev/dri:/dev/dri
    group_add:
      - "44"
      - "109"
  open-webui:
    image: ghcr.io/open-webui/open-webui:main
    container_name: hb-openwebui
    restart: unless-stopped
    networks: [homelab]
    depends_on:
      - ollama
    environment:
      - TZ=${TZ}
      - OLLAMA_BASE_URL=http://ollama:11434
      - WEBUI_SECRET_KEY=${WEBUI_SECRET_KEY}
      - ENABLE_SIGNUP=true
    volumes:
      - ./open-webui:/app/backend/data
    ports:
      - "3000:8080"
EOF
cat > "$WORK/install.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
mkdir -p /opt/homelab/ollama
cp /tmp/hv23-ollama/docker-compose.yml /opt/homelab/ollama/docker-compose.yml
cp /tmp/hv23-ollama/.env /opt/homelab/ollama/.env
cd /opt/homelab/ollama
docker network create homelab >/dev/null 2>&1 || true
docker compose pull
docker compose up -d
sleep 10
docker exec hb-ollama ollama pull llama3.1:8b || true
docker exec hb-ollama ollama pull dolphin-mixtral:latest || true
docker exec hb-ollama ollama pull nomic-embed-text || true
EOF
chmod +x "$WORK/install.sh"
rscp "$WORK" "$VM" "/tmp/"
rssh "$VM" "sudo /tmp/hv23-ollama/install.sh"
