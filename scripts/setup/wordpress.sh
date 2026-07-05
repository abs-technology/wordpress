#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

. /scripts/lib/logging.sh
. /scripts/lib/config.sh
. /scripts/lib/filesystem.sh
. /scripts/lib/validations.sh
. /scripts/lib/mariadb.sh
. /scripts/lib/wordpress_paths.sh

load_config

WORDPRESS_CONF_FILE="${WORDPRESS_DIR}/wp-config.php"
MARKER_INITIALIZED="${WORDPRESS_DIR}/.wordpress_initialized"

wait_for_db_connection() {
    local db_host="$1"
    local db_port="$2"
    local db_user="$3"
    local db_pass="$4"
    local db_name="$5"
    info "Waiting for database connection at ${db_host}:${db_port}..."

    check_mariadb_connection() {
        echo "SELECT 1" | mariadb_remote_execute "$db_host" "$db_port" "$db_name" "$db_user" "$db_pass"
    }

    if ! retry_while "check_mariadb_connection" 60 5; then
        error "Could not connect to the database server!"
        exit 1
    fi
    info "Database connection successful!"
}

check_database_has_data() {
    local prefix="${WORDPRESS_TABLE_PREFIX:-wp_}"
    local table_count
    table_count=$(echo "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '$5' AND table_name = '${prefix}options';" | \
        mariadb_remote_execute "$1" "$2" "$5" "$3" "$4" 2>/dev/null || echo "0")

    [[ "$table_count" -gt 0 ]]
}

generate_wp_config() {
    local config_file="$1"
    [[ -f "$config_file" ]] && return 0

    info "Generating wp-config.php via WP-CLI..."

    local extra_php="define('DISALLOW_FILE_EDIT', true);
define('DISABLE_WP_CRON', true);
define('FS_METHOD', 'direct');"

    if [[ "${WORDPRESS_PRODUCTION_MODE}" == "yes" ]]; then
        extra_php="${extra_php}
define('DISALLOW_FILE_MODS', true);"
    fi

    if [[ "${WORDPRESS_SSLPROXY}" == "yes" || "${WORDPRESS_REVERSEPROXY}" == "yes" ]]; then
        extra_php="${extra_php}
if (isset(\$_SERVER['HTTP_X_FORWARDED_PROTO']) && \$_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    \$_SERVER['HTTPS'] = 'on';
}"
    fi

    if [[ -n "${WORDPRESS_SITE_URL}" ]]; then
        extra_php="${extra_php}
define('WP_HOME', '${WORDPRESS_SITE_URL}');
define('WP_SITEURL', '${WORDPRESS_SITE_URL}');"
    fi

    wordpress_wp config create \
        --dbname="${WORDPRESS_DATABASE_NAME}" \
        --dbuser="${WORDPRESS_DATABASE_USER}" \
        --dbpass="${WORDPRESS_DATABASE_PASSWORD}" \
        --dbhost="${WORDPRESS_DATABASE_HOST}:${WORDPRESS_DATABASE_PORT_NUMBER}" \
        --dbprefix="${WORDPRESS_TABLE_PREFIX}" \
        --skip-check \
        --force \
        --extra-php="$extra_php"

    chown "${APP_USER}:${APP_GROUP}" "$config_file" 2>/dev/null || true
    chmod 640 "$config_file" 2>/dev/null || true
    info "wp-config.php generated successfully."
}

deploy_wordpress_source() {
    ensure_dir_exists "$WORDPRESS_DIR" "$APP_USER" "$APP_GROUP" "755"
    info "Copying pre-built WordPress source..."
    (cd "$WORDPRESS_SOURCE_DIR" && tar cf - .) | (cd "$WORDPRESS_DIR" && tar xf -)
    chown -R "${APP_USER}:${APP_GROUP}" "$WORDPRESS_DIR"
    find "$WORDPRESS_DIR" -type d -exec chmod 755 {} +
    find "$WORDPRESS_DIR" -type f -exec chmod 644 {} +
    info "WordPress source code deployed successfully."
}

detect_wordpress_upgrade_needed() {
    local image_version volume_version
    image_version=$(wordpress_read_version "$WORDPRESS_SOURCE_DIR" 2>/dev/null || echo "")
    volume_version=$(wordpress_read_version "$WORDPRESS_DIR" 2>/dev/null || echo "")

    [[ -z "$image_version" || -z "$volume_version" ]] && return 1
    [[ "$image_version" == "$volume_version" ]] && return 1

    if dpkg --compare-versions "$image_version" gt "$volume_version" 2>/dev/null; then
        info "Upgrade needed: volume=${volume_version}, image=${image_version}"
        return 0
    fi

    return 1
}

backup_database_for_upgrade() {
    local dest="$1/database.sql.gz"
    info "Backing up database to $dest..."
    MYSQL_PWD="$WORDPRESS_DATABASE_PASSWORD" mysqldump \
        -h "$WORDPRESS_DATABASE_HOST" \
        -P "$WORDPRESS_DATABASE_PORT_NUMBER" \
        -u "$WORDPRESS_DATABASE_USER" \
        "$WORDPRESS_DATABASE_NAME" | gzip > "$dest"
}

backup_code_for_upgrade() {
    local dest="$1/code.tar.gz"
    info "Backing up WordPress code to $dest..."
    tar -czf "$dest" -C "$WORDPRESS_DIR" .
}

restore_from_snapshot() {
    local workspace="$1"
    error "Upgrade failed — restoring from snapshot in $workspace"
    if [[ -f "$workspace/database.sql.gz" ]]; then
        gunzip -c "$workspace/database.sql.gz" | mariadb_remote_execute \
            "$WORDPRESS_DATABASE_HOST" "$WORDPRESS_DATABASE_PORT_NUMBER" \
            "$WORDPRESS_DATABASE_NAME" "$WORDPRESS_DATABASE_USER" "$WORDPRESS_DATABASE_PASSWORD"
    fi
    if [[ -f "$workspace/code.tar.gz" ]]; then
        find "$WORDPRESS_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
        tar -xzf "$workspace/code.tar.gz" -C "$WORDPRESS_DIR"
        chown -R "${APP_USER}:${APP_GROUP}" "$WORDPRESS_DIR"
    fi
    touch "${WORDPRESS_DIR}/.upgrade-aborted"
}

replace_wordpress_core() {
    info "Replacing WordPress core files (preserving wp-content/ and wp-config.php)..."
    rsync -a --delete \
        --exclude='wp-content/' \
        --exclude='wp-config.php' \
        --exclude='.htaccess' \
        --exclude='.wordpress_initialized' \
        --exclude='.upgrade-pending' \
        --exclude='.upgrade-aborted' \
        --exclude='.absi_*' \
        "${WORDPRESS_SOURCE_DIR}/" "${WORDPRESS_DIR}/"
    chown -R "${APP_USER}:${APP_GROUP}" "$WORDPRESS_DIR"
}

prune_old_upgrade_snapshots() {
    local retention="${WORDPRESS_UPGRADE_RETENTION:-5}"
    local backup_dir="${WORDPRESS_BACKUP_DIR}"
    local -a dirs=()
    local dir remove_count

    [[ -d "$backup_dir" ]] || return 0
    while IFS= read -r dir; do
        dirs+=("$dir")
    done < <(find "$backup_dir" -maxdepth 1 -type d -name 'upgrade-*' | sort)

    remove_count=$((${#dirs[@]} - retention))
    if (( remove_count > 0 )); then
        info "Pruning ${remove_count} old upgrade snapshot(s) (retention=${retention})..."
        for ((i = 0; i < remove_count; i++)); do
            rm -rf "${dirs[i]}"
        done
    fi
}

perform_wordpress_upgrade() {
    local workspace
    workspace="${WORDPRESS_BACKUP_DIR}/upgrade-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$workspace"
    chown "${APP_USER}:${APP_GROUP}" "$workspace"

    if [[ -f "${WORDPRESS_DIR}/.upgrade-aborted" ]]; then
        warn "Previous upgrade was aborted (.upgrade-aborted). Remove marker to retry."
        return 1
    fi

    (
        set -e
        backup_database_for_upgrade "$workspace"
        backup_code_for_upgrade "$workspace"
        replace_wordpress_core

        if [[ "${WORDPRESS_AUTO_DB_UPGRADE}" == "yes" ]]; then
            info "Running database upgrade (WORDPRESS_AUTO_DB_UPGRADE=yes)..."
            wordpress_wp core update-db --skip-plugins --skip-themes
            rm -f "${WORDPRESS_DIR}/.upgrade-pending"
        else
            info "Database upgrade deferred — finish via wp-admin or set WORDPRESS_AUTO_DB_UPGRADE=yes"
            touch "${WORDPRESS_DIR}/.upgrade-pending"
        fi
    ) || {
        restore_from_snapshot "$workspace"
        return 1
    }

    prune_old_upgrade_snapshots
    info "WordPress upgrade completed successfully."
}

install_wordpress() {
    info "Running first-time WordPress installation..."
    wait_for_db_connection \
        "$WORDPRESS_DATABASE_HOST" "$WORDPRESS_DATABASE_PORT_NUMBER" \
        "$WORDPRESS_DATABASE_USER" "$WORDPRESS_DATABASE_PASSWORD" \
        "$WORDPRESS_DATABASE_NAME"

    generate_wp_config "$WORDPRESS_CONF_FILE"

    local install_url="http://localhost"
    if [[ -n "${WORDPRESS_SITE_URL}" ]]; then
        install_url="${WORDPRESS_SITE_URL}"
    fi

    wordpress_wp core install \
        --url="${install_url}" \
        --title="${WORDPRESS_SITE_TITLE}" \
        --admin_user="${WORDPRESS_USERNAME}" \
        --admin_password="${WORDPRESS_PASSWORD}" \
        --admin_email="${WORDPRESS_EMAIL}" \
        --skip-email

    touch "$MARKER_INITIALIZED"
    info "WordPress installation completed."
}

run_standard_maintenance() {
    if wordpress_is_installed && check_database_has_data \
        "$WORDPRESS_DATABASE_HOST" "$WORDPRESS_DATABASE_PORT_NUMBER" \
        "$WORDPRESS_DATABASE_USER" "$WORDPRESS_DATABASE_PASSWORD" \
        "$WORDPRESS_DATABASE_NAME"; then
        if [[ -f "${WORDPRESS_DIR}/.upgrade-pending" && "${WORDPRESS_AUTO_DB_UPGRADE}" == "yes" ]]; then
            wordpress_wp core update-db --skip-plugins --skip-themes
            rm -f "${WORDPRESS_DIR}/.upgrade-pending"
        fi
    fi
}

# ============================================================================
# MAIN LOGIC
# ============================================================================

if [[ -d "$WORDPRESS_SOURCE_DIR" ]]; then
    if [[ ! -f "${WORDPRESS_DIR}/wp-includes/version.php" ]]; then
        info "First run detected. Initializing WordPress from pre-built source..."
        deploy_wordpress_source
    else
        info "Existing WordPress installation detected."
        if detect_wordpress_upgrade_needed; then
            perform_wordpress_upgrade || exit 1
        else
            info "WordPress version is up to date."
        fi
    fi
fi

ensure_dir_exists "$WORDPRESS_DIR" "$APP_USER" "$APP_GROUP" "755"
mkdir -p "${WORDPRESS_DIR}/wp-content/uploads" "${WORDPRESS_DIR}/wp-content/plugins" "${WORDPRESS_DIR}/wp-content/themes"
chown -R "${APP_USER}:${APP_GROUP}" "${WORDPRESS_DIR}/wp-content"

if wordpress_is_installed; then
    wait_for_db_connection \
        "$WORDPRESS_DATABASE_HOST" "$WORDPRESS_DATABASE_PORT_NUMBER" \
        "$WORDPRESS_DATABASE_USER" "$WORDPRESS_DATABASE_PASSWORD" \
        "$WORDPRESS_DATABASE_NAME"
    run_standard_maintenance
elif check_database_has_data \
    "$WORDPRESS_DATABASE_HOST" "$WORDPRESS_DATABASE_PORT_NUMBER" \
    "$WORDPRESS_DATABASE_USER" "$WORDPRESS_DATABASE_PASSWORD" \
    "$WORDPRESS_DATABASE_NAME"; then
    info "Database has data but wp-config.php is missing. Generating wp-config.php..."
    wait_for_db_connection \
        "$WORDPRESS_DATABASE_HOST" "$WORDPRESS_DATABASE_PORT_NUMBER" \
        "$WORDPRESS_DATABASE_USER" "$WORDPRESS_DATABASE_PASSWORD" \
        "$WORDPRESS_DATABASE_NAME"
    generate_wp_config "$WORDPRESS_CONF_FILE"
else
    install_wordpress
fi

chown -R "${APP_USER}:${APP_GROUP}" "$WORDPRESS_DIR"
find "${WORDPRESS_DIR}/wp-content" -type d -exec chmod 775 {} + 2>/dev/null || true

if wordpress_is_installed; then
    /scripts/setup/wordpress-theme.sh
fi

info "WordPress application setup finished."
