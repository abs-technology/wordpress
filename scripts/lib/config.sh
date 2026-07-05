#!/bin/bash
# Copyright Absi Technology. All Rights Reserved.
# SPDX-License-Identifier: Apache-2.0
# Central Configuration Library for Absi WordPress

. /scripts/lib/logging.sh

export APP_USER="${APP_USER:-absiuser}"
export APP_GROUP="${APP_GROUP:-absiuser}"
export APP_UID="${APP_UID:-1000}"
export APP_GID="${APP_GID:-1000}"

export WORDPRESS_DIR="${WORDPRESS_DIR:-/var/www/html}"
export WORDPRESS_SOURCE_DIR="${WORDPRESS_SOURCE_DIR:-/opt/wordpress-source}"
export WORDPRESS_BACKUP_DIR="${WORDPRESS_BACKUP_DIR:-/var/www/wordpress-backups}"
export WORDPRESS_UPGRADE_RETENTION="${WORDPRESS_UPGRADE_RETENTION:-5}"
export WORDPRESS_AUTO_DB_UPGRADE="${WORDPRESS_AUTO_DB_UPGRADE:-no}"
export WORDPRESS_PRODUCTION_MODE="${WORDPRESS_PRODUCTION_MODE:-no}"

export PHP_VERSION="${PHP_VERSION:-8.4}"
export PHP_INI_PATH="/etc/php/${PHP_VERSION}/fpm/php.ini"
export PHP_FPM_WWW_CONF="/etc/php/${PHP_VERSION}/fpm/pool.d/www.conf"
export PHP_FPM_SOCKET="/var/run/php/php${PHP_VERSION}-fpm.sock"

export PHP_MEMORY_LIMIT="${PHP_MEMORY_LIMIT:-512M}"
export PHP_MAX_INPUT_VARS="${PHP_MAX_INPUT_VARS:-5000}"
export PHP_POST_MAX_SIZE="${PHP_POST_MAX_SIZE:-2G}"
export PHP_UPLOAD_MAX_FILESIZE="${PHP_UPLOAD_MAX_FILESIZE:-2G}"
export PHP_MAX_EXECUTION_TIME="${PHP_MAX_EXECUTION_TIME:-256}"
export PHP_MAX_FILE_UPLOADS="${PHP_MAX_FILE_UPLOADS:-200}"

export WEB_SERVER_DAEMON_USER="${WEB_SERVER_DAEMON_USER:-$APP_USER}"
export WEB_SERVER_DAEMON_GROUP="${WEB_SERVER_DAEMON_GROUP:-$APP_GROUP}"
export WEB_SERVER_NAME="${WEB_SERVER_NAME:-localhost}"
export WEB_SERVER_ADMIN="${WEB_SERVER_ADMIN:-webmaster@localhost}"

export APACHE_CONFIG_DIR="/etc/apache2"
export APACHE_SITES_DIR="/etc/apache2/sites-available"
export APACHE_LOG_DIR="/var/log/apache2"
export APACHE_RUN_DIR="/var/run/apache2"
export APACHE_LOCK_DIR="/var/lock/apache2"

export SSL_CERT_DIR="/etc/ssl/certs"
export SSL_KEY_DIR="/etc/ssl/private"
export SSL_CERT_FILE="${SSL_CERT_DIR}/${WEB_SERVER_NAME}.crt"
export SSL_KEY_FILE="${SSL_KEY_DIR}/${WEB_SERVER_NAME}.key"

export SSL_COUNTRY="${SSL_COUNTRY:-VN}"
export SSL_STATE="${SSL_STATE:-HCM}"
export SSL_CITY="${SSL_CITY:-HCM}"
export SSL_ORGANIZATION="${SSL_ORGANIZATION:-ABSI}"
export SSL_COMMON_NAME="${SSL_COMMON_NAME:-$WEB_SERVER_NAME}"

export WORDPRESS_DATABASE_TYPE="${WORDPRESS_DATABASE_TYPE:-mariadb}"
export WORDPRESS_DATABASE_HOST="${WORDPRESS_DATABASE_HOST:-mariadb}"
export WORDPRESS_DATABASE_PORT_NUMBER="${WORDPRESS_DATABASE_PORT_NUMBER:-3306}"
export WORDPRESS_DATABASE_NAME="${WORDPRESS_DATABASE_NAME:-abs_wordpress_db}"
export WORDPRESS_DATABASE_USER="${WORDPRESS_DATABASE_USER:-abs_wordpress_user}"
export WORDPRESS_DATABASE_PASSWORD="${WORDPRESS_DATABASE_PASSWORD:-}"
export MARIADB_HOST="${MARIADB_HOST:-$WORDPRESS_DATABASE_HOST}"
export MARIADB_PORT_NUMBER="${MARIADB_PORT_NUMBER:-$WORDPRESS_DATABASE_PORT_NUMBER}"
export MARIADB_ROOT_PASSWORD="${MARIADB_ROOT_PASSWORD:-}"
export MARIADB_USER="${MARIADB_USER:-$WORDPRESS_DATABASE_USER}"
export MARIADB_PASSWORD="${MARIADB_PASSWORD:-$WORDPRESS_DATABASE_PASSWORD}"
export MARIADB_DATABASE="${MARIADB_DATABASE:-$WORDPRESS_DATABASE_NAME}"
export MARIADB_CHARACTER_SET="${MARIADB_CHARACTER_SET:-utf8mb4}"
export MARIADB_COLLATE="${MARIADB_COLLATE:-utf8mb4_unicode_ci}"

export WORDPRESS_USERNAME="${WORDPRESS_USERNAME:-abs_admin}"
export WORDPRESS_PASSWORD="${WORDPRESS_PASSWORD:-}"
export WORDPRESS_EMAIL="${WORDPRESS_EMAIL:-admin@example.com}"
export WORDPRESS_SITE_TITLE="${WORDPRESS_SITE_TITLE:-Absi Technology WordPress}"
export WORDPRESS_SITE_URL="${WORDPRESS_SITE_URL:-}"
export WORDPRESS_TABLE_PREFIX="${WORDPRESS_TABLE_PREFIX:-wp_}"
export WORDPRESS_CRON_MINUTES="${WORDPRESS_CRON_MINUTES:-5}"
export WORDPRESS_HOST="${WORDPRESS_HOST:-localhost}"
export WORDPRESS_REVERSEPROXY="${WORDPRESS_REVERSEPROXY:-no}"
export WORDPRESS_SSLPROXY="${WORDPRESS_SSLPROXY:-no}"

export WORDPRESS_INSTALL_DEMO="${WORDPRESS_INSTALL_DEMO:-yes}"
export WORDPRESS_PREBUILT_DIR="${WORDPRESS_PREBUILT_DIR:-/opt/wordpress-prebuilt}"
export WORDPRESS_DEMO_SITE_ID="${WORDPRESS_DEMO_SITE_ID:-59018}"
export WORDPRESS_DEMO_NAME="${WORDPRESS_DEMO_NAME:-Coffee House}"
export WORDPRESS_DEMO_PAGE_BUILDER="${WORDPRESS_DEMO_PAGE_BUILDER:-elementor}"

export SYSTEM_LOG_DIR="/var/log"
export SYSTEM_RUN_DIR="/var/run"
export SYSTEM_LOCK_DIR="/var/lock"
export SYSTEM_TMP_DIR="/tmp"

DB_INIT_MARKER="${WORDPRESS_BACKUP_DIR}/.absi_db_initialized"

_is_weak_secret() {
    local value="$1"
    [[ -z "$value" ]] && return 0
    [[ "$value" == CHANGE_THIS_* ]] && return 0
    [[ "$value" == password ]] && return 0
    [[ ${#value} -lt 12 ]] && return 0
    return 1
}

validate_config() {
    local errors=0

    if [[ -z "$APP_USER" ]]; then
        error "APP_USER is not set"
        ((errors++))
    fi

    if [[ -z "$PHP_VERSION" ]]; then
        error "PHP_VERSION is not set"
        ((errors++))
    fi

    if [[ -z "$WORDPRESS_DATABASE_HOST" ]]; then
        error "WORDPRESS_DATABASE_HOST is not set"
        ((errors++))
    fi

    if [[ ! "$WORDPRESS_TABLE_PREFIX" =~ ^[a-z0-9_]+$ ]]; then
        error "WORDPRESS_TABLE_PREFIX must match ^[a-z0-9_]+$"
        ((errors++))
    fi

    if [[ "$WORDPRESS_PRODUCTION_MODE" == "yes" ]]; then
        _is_weak_secret "$MARIADB_ROOT_PASSWORD" && { error "MARIADB_ROOT_PASSWORD is missing or too weak for production"; ((errors++)); }
        _is_weak_secret "$MARIADB_PASSWORD" && { error "MARIADB_PASSWORD is missing or too weak for production"; ((errors++)); }
        _is_weak_secret "$WORDPRESS_PASSWORD" && { error "WORDPRESS_PASSWORD is missing or too weak for production"; ((errors++)); }
        if [[ -z "$WORDPRESS_SITE_URL" ]]; then
            error "WORDPRESS_SITE_URL is required when WORDPRESS_PRODUCTION_MODE=yes"
            ((errors++))
        fi
    fi

    return $errors
}

load_config() {
    debug "Loading Absi WordPress configuration..."

    if validate_config; then
        debug "Configuration validation passed"
    else
        error "Configuration validation failed"
        exit 1
    fi
}

debug "Configuration library loaded"
