#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

. /scripts/lib/logging.sh
. /scripts/lib/config.sh
. /scripts/lib/mariadb.sh

load_config

DB_INIT_MARKER="${WORDPRESS_BACKUP_DIR}/.absi_db_initialized"

if [[ -f "$DB_INIT_MARKER" ]]; then
    info "Database bootstrap already completed ($DB_INIT_MARKER). Skipping root provisioning."
    check_user_connection() {
        echo "SELECT 1" | mariadb_remote_execute \
            "$MARIADB_HOST" "$MARIADB_PORT_NUMBER" \
            "$MARIADB_DATABASE" "$MARIADB_USER" "$MARIADB_PASSWORD"
    }
    if retry_while "check_user_connection" 30 2; then
        info "Application database user verified."
    else
        error "Database user connection failed after bootstrap marker exists."
        exit 1
    fi
    exit 0
fi

if [[ -z "$MARIADB_ROOT_PASSWORD" ]]; then
    error "MARIADB_ROOT_PASSWORD is required for first-time database bootstrap."
    exit 1
fi

info "Starting MariaDB Client setup for Absi Technology..."

check_db_server_connection() {
    echo "SELECT 1" | mariadb_remote_execute \
        "$MARIADB_HOST" "$MARIADB_PORT_NUMBER" \
        "$MARIADB_DATABASE" "root" "$MARIADB_ROOT_PASSWORD"
}

info "Waiting for database server to be ready..."
if ! retry_while "check_db_server_connection" 60 5; then
    error "Database server did not become ready!"
    exit 1
fi
info "Database server is ready."

info "Checking MariaDB server character set configuration..."
server_charset=$(echo "SHOW VARIABLES LIKE 'character_set_server';" | mariadb_remote_execute \
    "$MARIADB_HOST" "$MARIADB_PORT_NUMBER" "" "root" "$MARIADB_ROOT_PASSWORD" | cut -f2)

info "Server character set: $server_charset"

if [[ "$server_charset" != "utf8mb4" ]]; then
    warn "Server character set is not utf8mb4. Setting session defaults..."
    mariadb_remote_execute "$MARIADB_HOST" "$MARIADB_PORT_NUMBER" "" "root" "$MARIADB_ROOT_PASSWORD" <<EOF_SQL
SET GLOBAL character_set_server = 'utf8mb4';
SET GLOBAL collation_server = 'utf8mb4_unicode_ci';
SET GLOBAL character_set_database = 'utf8mb4';
SET GLOBAL collation_database = 'utf8mb4_unicode_ci';
EOF_SQL
    info "Server character set updated to utf8mb4"
fi

mariadb_ensure_database_exists "$MARIADB_DATABASE" \
    --character-set "$MARIADB_CHARACTER_SET" \
    --collate "$MARIADB_COLLATE" \
    --host "$MARIADB_HOST" \
    --port "$MARIADB_PORT_NUMBER" \
    -u "root" -p "$MARIADB_ROOT_PASSWORD"

mariadb_ensure_user_exists "$MARIADB_USER" \
    -p "$MARIADB_PASSWORD" \
    --host "$MARIADB_HOST" \
    --port "$MARIADB_PORT_NUMBER" \
    --root-user "root" --root-password "$MARIADB_ROOT_PASSWORD"

mariadb_ensure_user_has_database_privileges "$MARIADB_USER" "$MARIADB_DATABASE" "ALL" \
    --host "$MARIADB_HOST" \
    --port "$MARIADB_PORT_NUMBER" \
    --root-user "root" --root-password "$MARIADB_ROOT_PASSWORD"

check_user_connection() {
    echo "SELECT 1" | mariadb_remote_execute \
        "$MARIADB_HOST" "$MARIADB_PORT_NUMBER" \
        "$MARIADB_DATABASE" "$MARIADB_USER" "$MARIADB_PASSWORD"
}

info "Verifying application user connection..."
if ! retry_while "check_user_connection" 10 2; then
    error "Failed to connect with user $MARIADB_USER!"
    exit 1
fi

mkdir -p "$WORDPRESS_BACKUP_DIR"
touch "$DB_INIT_MARKER"
chown "${APP_USER}:${APP_GROUP}" "$DB_INIT_MARKER" 2>/dev/null || true
info "Database bootstrap completed. Marker: $DB_INIT_MARKER"
info "MariaDB client setup finished."
