#!/bin/bash
# Verify WordPress layout inside /opt/wordpress-source (run at Docker build time).
set -euo pipefail

ROOT="${1:-/opt/wordpress-source}"
PREFIX="${WORDPRESS_RELEASE_PREFIX:?WORDPRESS_RELEASE_PREFIX required}"

require_file() {
    local f="$1"
    if [[ ! -f "$ROOT/$f" ]]; then
        echo "FATAL: missing required file: $ROOT/$f" >&2
        exit 1
    fi
}

_parse_version_php_var() {
    local file=$1
    local var=$2
    sed -nE "/^[[:space:]]*\\\$${var}[[:space:]]*=/{
        s/^[^=]*=[[:space:]]*//
        s/[[:space:]]*;.*$//
        s/^[[:space:]]+//
        s/[[:space:]]+$//
        s/^['\"]+//
        s/['\"]+$//
        p
        q
    }" "$file"
}

require_file "wp-includes/version.php"
require_file "wp-admin/install.php"
require_file "wp-config-sample.php"
require_file "index.php"

VERSION_FILE="$ROOT/wp-includes/version.php"
WP_VERSION=$(_parse_version_php_var "$VERSION_FILE" "wp_version")

if [[ -z "$WP_VERSION" ]]; then
    echo "FATAL: could not parse wp_version from $VERSION_FILE" >&2
    exit 1
fi

echo "WordPress version=${WP_VERSION}"

case "$WP_VERSION" in
    ${PREFIX}*) echo "Release prefix OK (${PREFIX})" ;;
    *) echo "FATAL: version '${WP_VERSION}' does not match prefix '${PREFIX}'" >&2; exit 1 ;;
esac

printf '%s\n%s\n%s\n' \
    "${WORDPRESS_VERSION:?}" "${PREFIX}" "${WP_VERSION}" \
    > "$ROOT/.absi-build-metadata"

echo "Layout verification passed."
