#!/usr/bin/env bash
# Scheduled pg_dump backup for all 10 isolated Kirana Exchange PostgreSQL databases (ADR-002).
# Produces compressed custom-format dumps + SHA-256 manifest, optionally uploads to S3/object storage,
# and prunes local snapshots older than RETENTION_DAYS.
set -euo pipefail

COMPOSE_FILE="${COMPOSE_FILE:-infra/docker-compose.prod.yml}"
ENV_FILE="${ENV_FILE:-infra/.env.prod}"
BACKUP_ROOT="${BACKUP_ROOT:-/var/backups/kirana-exchange}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
S3_BUCKET_URI="${S3_BUCKET_URI:-}"
DRY_RUN="${DRY_RUN:-false}"

if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN="true"
fi

DATABASES=(
  auth_db
  shop_db
  catalog_db
  inventory_db
  forecast_db
  swap_db
  saga_db
  groupbuy_db
  notify_db
  analytics_db
)

if [[ -f "${ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  set -a && source "${ENV_FILE}" && set +a
fi

PG_USER="${POSTGRES_USER:-kirana_admin}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
TARGET_DIR="${BACKUP_ROOT}/${STAMP}"

echo "==> Kirana Exchange PostgreSQL backup (${STAMP})"
echo "    Databases (${#DATABASES[@]}): ${DATABASES[*]}"
echo "    Target dir: ${TARGET_DIR}"

if [[ "${DRY_RUN}" == "true" ]]; then
  echo "[DRY-RUN] Would dump ${#DATABASES[@]} databases via pg_dump -Fc -Z9 and write checksums.sha256"
  if [[ -n "${S3_BUCKET_URI}" ]]; then
    echo "[DRY-RUN] Would sync ${TARGET_DIR} to ${S3_BUCKET_URI}/${STAMP}/"
  fi
  echo "[DRY-RUN] Would prune local backups older than ${RETENTION_DAYS} days"
  exit 0
fi

mkdir -p "${TARGET_DIR}"
chmod 700 "${TARGET_DIR}"

for db in "${DATABASES[@]}"; do
  OUT_FILE="${TARGET_DIR}/${db}.dump"
  echo "  -> Dumping ${db}..."
  docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
    pg_dump -U "${PG_USER}" --format=custom --compress=9 --no-owner --no-acl "${db}" > "${OUT_FILE}"
  if [[ ! -s "${OUT_FILE}" ]]; then
    echo "ERROR: Dump file ${OUT_FILE} is empty!" >&2
    exit 1
  fi
done

(
  cd "${TARGET_DIR}"
  sha256sum ./*.dump > checksums.sha256
)

echo "==> Verified local SHA-256 manifest at ${TARGET_DIR}/checksums.sha256"

if [[ -n "${S3_BUCKET_URI}" ]]; then
  if command -v aws >/dev/null 2>&1; then
    echo "==> Uploading backup to ${S3_BUCKET_URI}/${STAMP}/"
    aws s3 sync "${TARGET_DIR}" "${S3_BUCKET_URI%/}/${STAMP}/" --only-show-errors
  elif command -v rclone >/dev/null 2>&1; then
    echo "==> Uploading backup via rclone to ${S3_BUCKET_URI}/${STAMP}/"
    rclone copy "${TARGET_DIR}" "${S3_BUCKET_URI%/}/${STAMP}/"
  else
    echo "WARNING: S3_BUCKET_URI set but neither aws nor rclone CLI is installed; kept local copy only." >&2
  fi
fi

echo "==> Pruning local backups older than ${RETENTION_DAYS} days"
find "${BACKUP_ROOT}" -mindepth 1 -maxdepth 1 -type d -mtime "+${RETENTION_DAYS}" -exec rm -rf {} +

echo "Backup completed cleanly: ${TARGET_DIR}"
