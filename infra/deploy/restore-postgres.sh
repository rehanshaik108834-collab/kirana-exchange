#!/usr/bin/env bash
# Verified PostgreSQL restore script for Kirana Exchange backups.
# Usage:
#   Safe rehearsal into scratch DBs (does NOT touch prod):
#     bash infra/deploy/restore-postgres.sh /var/backups/kirana-exchange/20261126T020000Z --test-restore
#   Full restore of a single DB or all 10 DBs:
#     bash infra/deploy/restore-postgres.sh /var/backups/kirana-exchange/20261126T020000Z [db_name]
set -euo pipefail

BACKUP_DIR="${1:?Usage: restore-postgres.sh <backup_dir> [--test-restore | <db_name>]}"
MODE_OR_DB="${2:-all}"

COMPOSE_FILE="${COMPOSE_FILE:-infra/docker-compose.prod.yml}"
ENV_FILE="${ENV_FILE:-infra/.env.prod}"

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

if [[ ! -d "${BACKUP_DIR}" ]]; then
  echo "ERROR: Backup directory '${BACKUP_DIR}' not found" >&2
  exit 1
fi

if [[ ! -f "${BACKUP_DIR}/checksums.sha256" ]]; then
  echo "ERROR: Missing checksums.sha256 in '${BACKUP_DIR}'; refusing unverified restore" >&2
  exit 1
fi

echo "==> Verifying SHA-256 checksums in ${BACKUP_DIR}"
(
  cd "${BACKUP_DIR}"
  sha256sum -c checksums.sha256
)

if [[ -f "${ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  set -a && source "${ENV_FILE}" && set +a
fi

PG_USER="${POSTGRES_USER:-kirana_admin}"

if [[ "${MODE_OR_DB}" == "--test-restore" ]]; then
  echo "==> Running non-destructive test restore into temporary scratch databases"
  for db in "${DATABASES[@]}"; do
    SCRATCH_DB="${db}_restore_verify"
    DUMP_FILE="${BACKUP_DIR}/${db}.dump"
    echo "  -> Testing ${db} into ${SCRATCH_DB}..."
    docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
      psql -v ON_ERROR_STOP=1 -U "${PG_USER}" -d postgres \
      -c "DROP DATABASE IF EXISTS \"${SCRATCH_DB}\";" \
      -c "CREATE DATABASE \"${SCRATCH_DB}\";"
    docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
      pg_restore -U "${PG_USER}" -d "${SCRATCH_DB}" --no-owner --no-acl < "${DUMP_FILE}"
    TABLE_COUNT="$(
      docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
        psql -tA -U "${PG_USER}" -d "${SCRATCH_DB}" \
        -c "SELECT count(*) FROM information_schema.tables WHERE table_schema='public';"
    )"
    echo "     OK: ${SCRATCH_DB} restored (${TABLE_COUNT} public tables)"
    docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
      psql -v ON_ERROR_STOP=1 -U "${PG_USER}" -d postgres \
      -c "DROP DATABASE IF EXISTS \"${SCRATCH_DB}\";"
  done
  echo "Test restore PASSED across all ${#DATABASES[@]} databases."
  exit 0
fi

TARGET_DBS=("${DATABASES[@]}")
if [[ "${MODE_OR_DB}" != "all" ]]; then
  TARGET_DBS=("${MODE_OR_DB}")
fi

for db in "${TARGET_DBS[@]}"; do
  DUMP_FILE="${BACKUP_DIR}/${db}.dump"
  if [[ ! -f "${DUMP_FILE}" ]]; then
    echo "ERROR: Missing dump file ${DUMP_FILE}" >&2
    exit 1
  fi
  echo "  -> Restoring ${db} from ${DUMP_FILE}..."
  docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
    pg_restore -U "${PG_USER}" -d "${db}" --clean --if-exists --no-owner --no-acl < "${DUMP_FILE}"
done

echo "Restore completed cleanly for: ${TARGET_DBS[*]}"
