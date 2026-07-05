#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

. /scripts/lib/logging.sh
. /scripts/lib/config.sh
. /scripts/lib/filesystem.sh
. /scripts/lib/service.sh
. /scripts/lib/validations.sh
. /scripts/lib/wordpress_paths.sh

load_config

_banner_release="unknown"
if [[ -r /opt/wordpress-source/.absi-build-metadata ]]; then
    _banner_release=$(sed -n '3p' /opt/wordpress-source/.absi-build-metadata)
elif [[ -r /opt/wordpress-source/wp-includes/version.php ]]; then
    _banner_release=$(wordpress_read_version /opt/wordpress-source)
fi
[[ -z "$_banner_release" ]] && _banner_release="unknown"
_banner_php=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || echo "8.4")

echo -e "\033[1;32mABS Technology WordPress\033[0m"
echo "  Core version : ${_banner_release}"
echo "  PHP version  : ${_banner_php}"
echo "  Web server   : Apache 2.4"
echo "Starting container at $(date '+%Y-%m-%d %H:%M:%S') ($(hostname))"
echo ""

debug "Starting entrypoint.sh"

info "Checking and fixing permissions for bind volumes..."

if [ -d "$WORDPRESS_DIR" ]; then
    if [ -z "$(ls -A "$WORDPRESS_DIR" 2>/dev/null)" ]; then
        info "Initializing WordPress source code to bind volume..."
        if [ -d "$WORDPRESS_SOURCE_DIR" ]; then
            cp -r "$WORDPRESS_SOURCE_DIR"/* "$WORDPRESS_DIR"/
            debug "WordPress source code copied to bind volume"
        fi
    fi

    if command -v setfacl >/dev/null 2>&1; then
        setfacl -R -m u:$APP_USER:rwx "$WORDPRESS_DIR" 2>/dev/null || true
        setfacl -R -m d:u:$APP_USER:rwx "$WORDPRESS_DIR" 2>/dev/null || true
    else
        chgrp -R $APP_USER "$WORDPRESS_DIR" 2>/dev/null || true
        chmod -R g+w "$WORDPRESS_DIR" 2>/dev/null || true
    fi
fi

info "WordPress cron will be started and monitored by wordpress-run.sh"

info "** Starting Absi WordPress setup **"

info "Setting up Apache..."
/scripts/setup/apache.sh

info "Setting up PHP..."
/scripts/setup/php.sh

info "Setting up SSL certificates..."
/scripts/setup/ssl.sh

info "Setting up Database Client..."
/scripts/setup/mariadb.sh

info "Setting up WordPress application..."
/scripts/setup/wordpress.sh

info "Setting up load balancer configuration..."
/scripts/setup/load-balancer.sh

if [[ ! -f "$WORDPRESS_DIR/.absi_scripts_initialized" && -d "/docker-entrypoint-init.d" ]]; then
    info "Executing custom user scripts..."
    read -r -a init_scripts <<< "$(find "/docker-entrypoint-init.d" -type f -print0 | sort -z | xargs -0)"
    if [[ "${#init_scripts[@]}" -gt 0 ]]; then
        mkdir -p "$WORDPRESS_DIR"
        for init_script in "${init_scripts[@]}"; do
            script_extension="${init_script##*.}"
            case "$script_extension" in
                "sh") /docker-entrypoint-init.d/shell.sh "$init_script" ;;
                "php") /docker-entrypoint-init.d/php.sh "$init_script" ;;
                "sql"|"sql.gz") /docker-entrypoint-init.d/sql-mariadb.sh "$init_script" ;;
                *) warn "Skipping unknown init script type: $init_script" ;;
            esac
        done
    fi
    touch "$WORDPRESS_DIR/.absi_scripts_initialized"
fi

info "** Absi WordPress setup finished! **"

info "** Starting Absi WordPress services **"
exec /scripts/wordpress-run.sh
