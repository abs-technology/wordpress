#!/bin/bash
# Install pre-baked Kadence theme and import Coffee House starter demo (first run only).
set -o errexit
set -o nounset
set -o pipefail

. /scripts/lib/logging.sh
. /scripts/lib/config.sh
. /scripts/lib/wordpress_paths.sh

load_config

DEMO_MARKER="${WORDPRESS_BACKUP_DIR}/.absi_demo_installed"
PREBUILT_DIR="${WORDPRESS_PREBUILT_DIR:-/opt/wordpress-prebuilt}"
KADENCE_THEME_SRC="${PREBUILT_DIR}/themes/kadence"
KADENCE_BLOCKS_SRC="${PREBUILT_DIR}/plugins/kadence-blocks"
STARTER_TEMPLATES_SRC="${PREBUILT_DIR}/plugins/astra-sites"
DEMO_PAGE_BUILDER="${WORDPRESS_DEMO_PAGE_BUILDER:-elementor}"
DEMO_SITE_ID="${WORDPRESS_DEMO_SITE_ID:-59018}"

# Coffee House (Elementor) required plugins — must match manual Starter Templates wizard.
DEMO_PLUGIN_SLUGS=(
    kadence-blocks
    astra-sites
    elementor
    wpforms-lite
    header-footer-elementor
    sureforms
)

should_install_demo() {
    [[ "${WORDPRESS_INSTALL_DEMO:-yes}" == "yes" ]] || return 1
    [[ "${WORDPRESS_PRODUCTION_MODE}" != "yes" ]] || return 1
    [[ -f "$DEMO_MARKER" ]] && return 1
    wordpress_is_installed || return 1
    [[ -d "$KADENCE_THEME_SRC" && -d "$STARTER_TEMPLATES_SRC" ]] || return 1
    return 0
}

deploy_prebuilt_extension() {
    local src="$1"
    local dest="$2"
    local label="$3"

    if [[ ! -d "$src" ]]; then
        warn "Pre-built ${label} not found at ${src}, skipping."
        return 1
    fi

    mkdir -p "$dest"
    rsync -a --delete "${src}/" "${dest}/"
    info "Deployed pre-built ${label} to ${dest}"
}

run_starter_templates_cli() {
    wordpress_wp starter-templates "$@" || wordpress_wp astra-sites "$@"
}

verify_demo_import() {
    local page_count home_id
    page_count=$(wordpress_wp post list --post_type=page --post_status=publish --format=count 2>/dev/null || echo 0)
    [[ "$page_count" -ge 2 ]] || return 1

    if [[ "$DEMO_PAGE_BUILDER" == "elementor" ]]; then
        wordpress_wp plugin is-active elementor >/dev/null 2>&1 || return 1
        home_id=$(wordpress_wp option get page_on_front 2>/dev/null || echo 0)
        [[ -n "$home_id" && "$home_id" != "0" ]] || return 1
    fi

    return 0
}

finalize_demo_import() {
    info "Finalizing demo import (flush CSS, permalinks, cache)..."
    if wordpress_wp plugin is-active elementor >/dev/null 2>&1; then
        wordpress_wp elementor flush-css --regenerate >/dev/null 2>&1 \
            || wordpress_wp elementor flush-css >/dev/null 2>&1 \
            || true
    fi
    wordpress_wp rewrite flush --hard >/dev/null 2>&1 || wordpress_wp rewrite flush >/dev/null 2>&1 || true
    wordpress_wp cache flush >/dev/null 2>&1 || true
}

install_kadence_demo() {
    if ! should_install_demo; then
        if [[ -f "$DEMO_MARKER" ]]; then
            debug "Starter demo already installed (${DEMO_MARKER})."
        elif [[ "${WORDPRESS_PRODUCTION_MODE}" == "yes" ]]; then
            info "Demo import skipped (WORDPRESS_PRODUCTION_MODE=yes)."
        elif [[ "${WORDPRESS_INSTALL_DEMO:-yes}" != "yes" ]]; then
            info "Demo import skipped (WORDPRESS_INSTALL_DEMO=${WORDPRESS_INSTALL_DEMO})."
        fi
        return 0
    fi

    info "Installing Kadence theme and ${WORDPRESS_DEMO_NAME:-Coffee House} starter demo (${DEMO_PAGE_BUILDER})..."

    deploy_prebuilt_extension "$KADENCE_THEME_SRC" "${WORDPRESS_DIR}/wp-content/themes/kadence" "Kadence theme" \
        || { warn "Failed to deploy Kadence theme."; return 0; }

    local slug src
    for slug in "${DEMO_PLUGIN_SLUGS[@]}"; do
        src="${PREBUILT_DIR}/plugins/${slug}"
        [[ -d "$src" ]] && deploy_prebuilt_extension "$src" "${WORDPRESS_DIR}/wp-content/plugins/${slug}" "${slug} plugin" || true
    done

    chown -R "${APP_USER}:${APP_GROUP}" "${WORDPRESS_DIR}/wp-content/themes/kadence" "${WORDPRESS_DIR}/wp-content/plugins" 2>/dev/null || true

    wordpress_wp theme activate kadence

    local activate_plugins=()
    for slug in "${DEMO_PLUGIN_SLUGS[@]}"; do
        [[ -d "${WORDPRESS_DIR}/wp-content/plugins/${slug}" ]] && activate_plugins+=("$slug")
    done
    if ((${#activate_plugins[@]} > 0)); then
        wordpress_wp plugin activate "${activate_plugins[@]}" --quiet
    fi

    info "Setting page builder to ${DEMO_PAGE_BUILDER} for Coffee House demo..."
    run_starter_templates_cli page_builder set "$DEMO_PAGE_BUILDER" >/dev/null 2>&1 || true

    info "Importing starter demo (site ID ${DEMO_SITE_ID}) — requires network, may take 5–15 minutes..."
    export WP_CLI_PHP_ARGS="${WP_CLI_PHP_ARGS:-} -d max_execution_time=900 -d memory_limit=512M"

    if run_starter_templates_cli import "$DEMO_SITE_ID" --yes --reset; then
        finalize_demo_import
        if verify_demo_import; then
            touch "$DEMO_MARKER"
            chown "${APP_USER}:${APP_GROUP}" "$DEMO_MARKER" 2>/dev/null || true
            info "Kadence + Coffee House demo imported and verified successfully."
        else
            warn "Demo import finished but verification failed (missing pages/Elementor/homepage)."
            warn "Remove ${DEMO_MARKER} and re-run, or import via Appearance > Starter Templates."
        fi
    else
        warn "Starter demo import failed. Kadence theme is active; import manually via Appearance > Starter Templates."
        return 0
    fi
}

install_kadence_demo
