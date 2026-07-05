#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

. /scripts/lib/logging.sh
. /scripts/lib/config.sh
. /scripts/lib/service.sh
. /scripts/lib/wordpress_paths.sh

load_config

_forwardTerm() {
    warn "Caught signal SIGTERM, passing it to child processes..."
    kill "$(jobs -p)"
    wait
    exit $?
}
trap _forwardTerm TERM

info "** Setting up continuous WordPress cron monitoring **"

start_cron() {
    if ! [[ "$WORDPRESS_CRON_MINUTES" =~ ^[0-9]+$ ]] || [ "$WORDPRESS_CRON_MINUTES" -lt 1 ]; then
        warn "Invalid WORDPRESS_CRON_MINUTES value: $WORDPRESS_CRON_MINUTES. Using default: 5 minutes"
        WORDPRESS_CRON_MINUTES=5
    fi

    local cron_seconds=$((WORDPRESS_CRON_MINUTES * 60))
    info "Starting WordPress cron every ${WORDPRESS_CRON_MINUTES} minute(s)"

    (
        while true; do
            if wordpress_is_installed; then
                wordpress_wp cron event run --due-now >/dev/null 2>&1 || true
            fi
            sleep "$cron_seconds"
        done
    ) > /tmp/wordpress-cron.log 2>&1 &

    echo $! > /tmp/wordpress-cron.pid
    info "WordPress cron process started (PID: $!)"
}

monitor_cron() {
    while true; do
        sleep 30
        if [ -f /tmp/wordpress-cron.pid ]; then
            CRON_PID=$(cat /tmp/wordpress-cron.pid)
            if ! kill -0 "$CRON_PID" 2>/dev/null; then
                warn "WordPress cron process died, restarting..."
                start_cron
            fi
        else
            warn "WordPress cron PID file missing, starting cron..."
            start_cron
        fi
    done
}

start_cron
monitor_cron &

info "** Starting PHP-FPM **"
php-fpm${PHP_VERSION} -F &

info "** Starting Apache **"
exec apache2 -DFOREGROUND
