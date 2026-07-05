#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

. /scripts/lib/logging.sh
. /scripts/lib/config.sh
. /scripts/lib/filesystem.sh

load_config

info "Starting Apache setup for Absi Technology..."

ensure_user_exists "$WEB_SERVER_DAEMON_USER" "$WEB_SERVER_DAEMON_GROUP"
ensure_dir_exists "/var/log/apache2" "$WEB_SERVER_DAEMON_USER" "$WEB_SERVER_DAEMON_GROUP" "775"
ensure_dir_exists "/var/run/apache2" "$WEB_SERVER_DAEMON_USER" "$WEB_SERVER_DAEMON_GROUP" "775"

PHP_VERSION="${PHP_VERSION:-8.4}"
info "Configuring Apache for PHP ${PHP_VERSION}..."

_replace_in_file() {
    local pattern="$1"
    local replacement="$2"
    local file="$3"
    sed -i "s|${pattern}|${replacement}|g" "$file"
}

if [[ -f "$APACHE_CONFIG_DIR/apache2.conf" ]]; then
    _replace_in_file "php[0-9]\+\.[0-9]\+-fpm\.sock" "php${PHP_VERSION}-fpm.sock" "$APACHE_CONFIG_DIR/apache2.conf"
    sed -i "s|^ServerName .*|ServerName ${WEB_SERVER_NAME}|" "$APACHE_CONFIG_DIR/apache2.conf"
    sed -i "s|^User .*|User ${WEB_SERVER_DAEMON_USER}|" "$APACHE_CONFIG_DIR/apache2.conf"
    sed -i "s|^Group .*|Group ${WEB_SERVER_DAEMON_GROUP}|" "$APACHE_CONFIG_DIR/apache2.conf"
    _replace_in_file "/var/www/html" "$WORDPRESS_DIR" "$APACHE_CONFIG_DIR/apache2.conf"
fi

for site in "$APACHE_SITES_DIR/000-default.conf" "$APACHE_SITES_DIR/000-default-ssl.conf"; do
    [[ -f "$site" ]] || continue
    _replace_in_file "php[0-9]\+\.[0-9]\+-fpm\.sock" "php${PHP_VERSION}-fpm.sock" "$site"
    sed -i "s|^\\([[:space:]]*ServerName\\)[[:space:]].*|\\1 ${WEB_SERVER_NAME}|" "$site"
    sed -i "s|^\\([[:space:]]*ServerAdmin\\)[[:space:]].*|\\1 ${WEB_SERVER_ADMIN}|" "$site"
    _replace_in_file "/var/www/html" "$WORDPRESS_DIR" "$site"
done

if [[ -f "$APACHE_SITES_DIR/000-default-ssl.conf" ]]; then
    _replace_in_file "/etc/ssl/certs/localhost\.crt" "$SSL_CERT_FILE" "$APACHE_SITES_DIR/000-default-ssl.conf"
    _replace_in_file "/etc/ssl/private/localhost\.key" "$SSL_KEY_FILE" "$APACHE_SITES_DIR/000-default-ssl.conf"
fi

if [[ -f "/etc/apache2/conf-available/wordpress-hardening.conf" ]]; then
    _replace_in_file "/var/www/html" "$WORDPRESS_DIR" "/etc/apache2/conf-available/wordpress-hardening.conf"
fi

info "Apache configuration updated for PHP ${PHP_VERSION}"
info "Apache setup finished."
