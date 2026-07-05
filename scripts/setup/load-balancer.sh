#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

# Load balancer setup script for Absi Technology WordPress
. /scripts/lib/logging.sh
. /scripts/lib/config.sh

# Load centralized configuration
load_config

info "Setting up load balancer configuration for WordPress..."

UPLOADS_DIR="${WORDPRESS_DIR}/wp-content/uploads"
if [[ ! -d "$UPLOADS_DIR" ]]; then
    info "Creating uploads directory: $UPLOADS_DIR"
    mkdir -p "$UPLOADS_DIR"
    chown -R $APP_USER:$APP_GROUP "$UPLOADS_DIR"
    chmod 775 "$UPLOADS_DIR"
fi

chown -R $APP_USER:$APP_GROUP "${WORDPRESS_DIR}/wp-content" 2>/dev/null || true
find "${WORDPRESS_DIR}/wp-content" -type d -exec chmod 775 {} + 2>/dev/null || true
find "${WORDPRESS_DIR}/wp-content" -type f -exec chmod 664 {} + 2>/dev/null || true

info "Load balancer configuration completed" 