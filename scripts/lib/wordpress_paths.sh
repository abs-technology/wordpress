#!/bin/bash
# WordPress path helpers for Absi Technology containers.

wordpress_version_file() {
    local root="${1:-$WORDPRESS_DIR}"
    echo "${root%/}/wp-includes/version.php"
}

wordpress_read_version() {
    local file
    file=$(wordpress_version_file "${1:-$WORDPRESS_DIR}")
    [[ ! -f "$file" ]] && return 1

    sed -nE "/^[[:space:]]*\\\$wp_version[[:space:]]*=/{
        s/^[^=]*=[[:space:]]*//
        s/[[:space:]]*;.*\$//
        s/^[[:space:]]+//
        s/[[:space:]]+\$//
        s/^['\"]+//
        s/['\"]+\$//
        p
        q
    }" "$file"
}

wordpress_is_installed() {
    [[ -f "${WORDPRESS_DIR}/wp-config.php" ]]
}

wordpress_wp() {
    wp --path="$WORDPRESS_DIR" "$@"
}
