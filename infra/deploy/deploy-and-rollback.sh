#!/usr/bin/env bash
# SHA-tagged deployment and instant rollback script for Kirana Exchange (Phase 13).
# Usage:
#   bash infra/deploy/deploy-and-rollback.sh deploy sha-abc1234
#   bash infra/deploy/deploy-and-rollback.sh rollback [sha-prev123]
set -euo pipefail

ACTION="${1:?Usage: deploy-and-rollback.sh <deploy|rollback> [image_tag]}"
REQUESTED_TAG="${2:-}"

COMPOSE_FILE="${COMPOSE_FILE:-infra/docker-compose.prod.yml}"
ENV_FILE="${ENV_FILE:-infra/.env.prod}"
STATE_FILE="${STATE_FILE:-infra/.previous_image_tag}"
HEALTH_BASE_URL="${HEALTH_BASE_URL:-http://127.0.0.1:8080}"
HEALTH_RETRIES="${HEALTH_RETRIES:-24}"
HEALTH_INTERVAL_SEC="${HEALTH_INTERVAL_SEC:-5}"
DRY_RUN="${DRY_RUN:-false}"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "ERROR: ${ENV_FILE} not found. Copy infra/.env.prod.example to ${ENV_FILE} first." >&2
  exit 1
fi

current_tag() {
  grep -E '^IMAGE_TAG=' "${ENV_FILE}" | tail -n 1 | cut -d'=' -f2- || echo "latest"
}

set_env_tag() {
  local new_tag="$1"
  local tmp_file
  tmp_file="$(mktemp)"
  awk -v tag="${new_tag}" '
    BEGIN { updated = 0 }
    /^IMAGE_TAG=/ { print "IMAGE_TAG=" tag; updated = 1; next }
    { print }
    END { if (!updated) print "IMAGE_TAG=" tag }
  ' "${ENV_FILE}" > "${tmp_file}"
  mv "${tmp_file}" "${ENV_FILE}"
}

verify_health() {
  local attempt=1
  while [[ "${attempt}" -le "${HEALTH_RETRIES}" ]]; do
    if curl -fsS "${HEALTH_BASE_URL}/healthz" >/dev/null 2>&1 \
      && curl -fsS "${HEALTH_BASE_URL}/v1/auth/health" >/dev/null 2>&1; then
      echo "==> Health checks PASSED on attempt ${attempt}/${HEALTH_RETRIES}"
      return 0
    fi
    echo "    Waiting for healthy gateway & web-app (${attempt}/${HEALTH_RETRIES})..."
    sleep "${HEALTH_INTERVAL_SEC}"
    attempt=$((attempt + 1))
  done
  return 1
}

apply_tag() {
  local tag="$1"
  echo "==> Applying IMAGE_TAG=${tag}"
  set_env_tag "${tag}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    echo "[DRY-RUN] Would run docker compose pull && docker compose up -d --remove-orphans"
    return 0
  fi
  docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" pull
  docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" up -d --remove-orphans
}

case "${ACTION}" in
  deploy)
    if [[ -z "${REQUESTED_TAG}" ]]; then
      echo "ERROR: deploy requires an image tag (e.g., sha-a1b2c3d)" >&2
      exit 1
    fi
    PREV_TAG="$(current_tag)"
    echo "${PREV_TAG}" > "${STATE_FILE}"
    echo "==> Recorded rollback tag: ${PREV_TAG} -> ${STATE_FILE}"

    apply_tag "${REQUESTED_TAG}"
    if [[ "${DRY_RUN}" == "true" ]]; then
      echo "[DRY-RUN] Deploy flow validated."
      exit 0
    fi

    if ! verify_health; then
      echo "ERROR: Deployment of ${REQUESTED_TAG} failed health checks! Auto-rolling back to ${PREV_TAG}..." >&2
      apply_tag "${PREV_TAG}"
      verify_health
      echo "Auto-rollback to ${PREV_TAG} succeeded."
      exit 1
    fi
    echo "Deployment of ${REQUESTED_TAG} verified and live."
    ;;

  rollback)
    TARGET_TAG="${REQUESTED_TAG}"
    if [[ -z "${TARGET_TAG}" ]]; then
      if [[ ! -f "${STATE_FILE}" ]]; then
        echo "ERROR: No target tag supplied and ${STATE_FILE} does not exist" >&2
        exit 1
      fi
      TARGET_TAG="$(cat "${STATE_FILE}")"
    fi
    echo "==> Rolling back to IMAGE_TAG=${TARGET_TAG}"
    apply_tag "${TARGET_TAG}"
    if [[ "${DRY_RUN}" != "true" ]]; then
      verify_health
    fi
    echo "Rollback to ${TARGET_TAG} complete."
    ;;

  *)
    echo "ERROR: Unknown action '${ACTION}'. Expected 'deploy' or 'rollback'." >&2
    exit 1
    ;;
esac
