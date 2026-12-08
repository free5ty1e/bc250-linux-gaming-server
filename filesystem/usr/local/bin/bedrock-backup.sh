#!/usr/bin/env bash
set -euo pipefail

INSTANCE="${1:-survival}"
BACKUP_BASE="/mnt/primedatapool/FileSrvData/Games2026/MinecraftBedrockServer/minecraft-bedrock-server-backups"

case "${INSTANCE,,}" in
    survival)
        SRC_DIR="/opt/bedrock-survival"
        DEST_DIR="${BACKUP_BASE}/backups"
        ;;
    creative)
        SRC_DIR="/opt/bedrock-creative"
        DEST_DIR="${BACKUP_BASE}/backups-creative"
        ;;
    *)
        echo "Usage: $0 {survival|creative}" >&2
        exit 1
        ;;
esac

mkdir -p "${DEST_DIR}"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
ARCHIVE="${DEST_DIR}/bedrock_${INSTANCE}_${TIMESTAMP}.tar.gz"

echo "[$(date)] Starting pre-launch backup for ${INSTANCE} from ${SRC_DIR}..."

ITEMS_TO_BACKUP=()
for item in worlds server.properties permissions.json allowlist.json valid_known_packs.json behavior_packs resource_packs; do
    if [ -e "${SRC_DIR}/${item}" ]; then
        ITEMS_TO_BACKUP+=("${item}")
    fi
done

if [ ${#ITEMS_TO_BACKUP[@]} -eq 0 ]; then
    echo "No files found to backup in ${SRC_DIR}."
    exit 0
fi

tar -czf "${ARCHIVE}" -C "${SRC_DIR}" "${ITEMS_TO_BACKUP[@]}"
chown minecraft:minecraft "${ARCHIVE}" 2>/dev/null || true
echo "[$(date)] Backup created successfully: ${ARCHIVE} ($(du -h "${ARCHIVE}" | cut -f1))"
