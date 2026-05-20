#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/utils/logging.sh"; start_log "immich-service-install"
source "$ROOT_DIR/utils/env-loader.sh"; load_all_env
source "$ROOT_DIR/utils/remote.sh"
VM=106; WORK=/tmp/hv23-immich; rm -rf "$WORK"; mkdir -p "$WORK"
IMMICH_DB_PASS="${IMMICH_DB_PASS:-$MEDIA_PASS}"
source "$ROOT_DIR/utils/env-write.sh"
{
  write_env_header
  write_env_line TZ "${TZ:-Europe/Istanbul}"
  write_env_line UPLOAD_LOCATION "/mnt/photos/immich-upload"
  write_env_line DB_USERNAME "postgres"
  write_env_line DB_PASSWORD "$IMMICH_DB_PASS"
  write_env_line DB_DATABASE_NAME "immich"
  write_env_line IMMICH_VERSION "release"
} > "$WORK/.env"
cat > "$WORK/docker-compose.yml" <<'EOF'
networks:
  homelab:
    external: true
services:
  immich-server:
    container_name: hb-immich-server
    image: ghcr.io/immich-app/immich-server:${IMMICH_VERSION:-release}
    restart: unless-stopped
    networks: [homelab]
    depends_on:
      - redis
      - database
    environment:
      - TZ=${TZ}
      - DB_HOSTNAME=database
      - DB_USERNAME=${DB_USERNAME}
      - DB_PASSWORD=${DB_PASSWORD}
      - DB_DATABASE_NAME=${DB_DATABASE_NAME}
      - REDIS_HOSTNAME=redis
    volumes:
      - ${UPLOAD_LOCATION}:/usr/src/app/upload
      - /etc/localtime:/etc/localtime:ro
    ports:
      - "2283:2283"
    devices:
      - /dev/dri:/dev/dri
    group_add:
      - "44"
      - "109"
  immich-machine-learning:
    container_name: hb-immich-machine-learning
    image: ghcr.io/immich-app/immich-machine-learning:${IMMICH_VERSION:-release}
    restart: unless-stopped
    networks: [homelab]
    volumes:
      - ./model-cache:/cache
  redis:
    container_name: hb-immich-redis
    image: docker.io/redis:7-alpine
    restart: unless-stopped
    networks: [homelab]
  database:
    container_name: hb-immich-postgres
    image: ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0
    restart: unless-stopped
    networks: [homelab]
    environment:
      - POSTGRES_PASSWORD=${DB_PASSWORD}
      - POSTGRES_USER=${DB_USERNAME}
      - POSTGRES_DB=${DB_DATABASE_NAME}
      - POSTGRES_INITDB_ARGS=--data-checksums
    volumes:
      - ./postgres:/var/lib/postgresql/data
EOF
cat > "$WORK/install.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
mkdir -p /opt/homelab/immich /mnt/photos/immich-upload /mnt/private-photos
cp /tmp/hv23-immich/docker-compose.yml /opt/homelab/immich/docker-compose.yml
cp /tmp/hv23-immich/.env /opt/homelab/immich/.env
cd /opt/homelab/immich
docker network create homelab >/dev/null 2>&1 || true
docker compose pull
docker compose up -d
EOF
chmod +x "$WORK/install.sh"
rscp "$WORK" "$VM" "/tmp/"
rssh "$VM" "sudo /tmp/hv23-immich/install.sh"
