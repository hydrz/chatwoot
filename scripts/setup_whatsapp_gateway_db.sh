#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ENV_FILE:-$ROOT_DIR/.env}"
COMPOSE_FILE="${COMPOSE_FILE:-$ROOT_DIR/docker-compose.production.yaml}"
GATEWAY_ROLE="evolution"
GATEWAY_DATABASE="evolution"

if [[ ! -f "$COMPOSE_FILE" ]]; then
  echo "Compose file not found: $COMPOSE_FILE" >&2
  exit 1
fi

read_env_value() {
  local key="$1"
  local value="${!key:-}"

  if [[ -n "$value" ]]; then
    printf '%s' "$value"
    return
  fi

  if [[ -f "$ENV_FILE" ]]; then
    value="$(grep -E "^[[:space:]]*${key}=" "$ENV_FILE" | tail -n 1 | cut -d= -f2- || true)"
    value="${value%\"}"
    value="${value#\"}"
    value="${value%\'}"
    value="${value#\'}"
    printf '%s' "$value"
  fi
}

POSTGRES_USERNAME="$(read_env_value POSTGRES_USERNAME)"
POSTGRES_USERNAME="${POSTGRES_USERNAME:-postgres}"
POSTGRES_PASSWORD="$(read_env_value POSTGRES_PASSWORD)"
WHATSAPP_GATEWAY_DB_PASSWORD="$(read_env_value WHATSAPP_GATEWAY_DB_PASSWORD)"

if [[ -z "$WHATSAPP_GATEWAY_DB_PASSWORD" ]]; then
  echo "WHATSAPP_GATEWAY_DB_PASSWORD is not set. Add it to the deployment .env (generate with: openssl rand -hex 32)." >&2
  exit 1
fi

COMPOSE_ARGS=(-f "$COMPOSE_FILE")
if [[ -f "$ENV_FILE" ]]; then
  COMPOSE_ARGS=(--env-file "$ENV_FILE" -f "$COMPOSE_FILE")
fi

compose() {
  docker compose "${COMPOSE_ARGS[@]}" "$@"
}

run_psql() {
  compose exec -T -e PGPASSWORD="$POSTGRES_PASSWORD" postgres \
    psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USERNAME" -d postgres "$@"
}

role_exists="$(run_psql -tAc "SELECT 1 FROM pg_roles WHERE rolname = '${GATEWAY_ROLE}'")"
if [[ "$role_exists" == "1" ]]; then
  echo "Role ${GATEWAY_ROLE} already exists; aligning its password."
  run_psql -v gateway_password="$WHATSAPP_GATEWAY_DB_PASSWORD" >/dev/null <<SQL
ALTER ROLE ${GATEWAY_ROLE} WITH LOGIN PASSWORD :'gateway_password';
SQL
else
  echo "Creating role ${GATEWAY_ROLE}."
  run_psql -v gateway_password="$WHATSAPP_GATEWAY_DB_PASSWORD" >/dev/null <<SQL
CREATE ROLE ${GATEWAY_ROLE} WITH LOGIN PASSWORD :'gateway_password';
SQL
fi

database_exists="$(run_psql -tAc "SELECT 1 FROM pg_database WHERE datname = '${GATEWAY_DATABASE}'")"
if [[ "$database_exists" == "1" ]]; then
  echo "Database ${GATEWAY_DATABASE} already exists; ensuring owner ${GATEWAY_ROLE}."
  run_psql -c "ALTER DATABASE ${GATEWAY_DATABASE} OWNER TO ${GATEWAY_ROLE};" >/dev/null
else
  echo "Creating database ${GATEWAY_DATABASE} owned by ${GATEWAY_ROLE}."
  run_psql -c "CREATE DATABASE ${GATEWAY_DATABASE} OWNER ${GATEWAY_ROLE};" >/dev/null
fi

echo "WhatsApp gateway database is ready (role ${GATEWAY_ROLE}, database ${GATEWAY_DATABASE})."
