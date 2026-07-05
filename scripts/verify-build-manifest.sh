#!/bin/bash
# Verify versions.lock matches Dockerfile, Makefile, docker-compose.yml, and cloudbuild.yaml.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCK="$ROOT/versions.lock"
errors=0

err() { printf 'ERROR: %s\n' "$1"; errors=$((errors + 1)); }

if [[ ! -f "$LOCK" ]]; then
    echo "FATAL: $LOCK not found" >&2
    exit 1
fi

while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${line// /}" ]] && continue
    key="${line%% := *}"
    val="${line#* := }"
    key="${key// /}"
    export "$key=$val"
done < "$LOCK"

check_eq() {
    local label=$1 expected=$2 actual=$3
    [[ "$expected" == "$actual" ]] || err "$label: expected '$expected', got '$actual'"
}

df_wp=$(grep -E '^ARG WORDPRESS_VERSION=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_prefix=$(grep -E '^ARG WORDPRESS_RELEASE_PREFIX=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_php=$(grep -E '^ARG PHP_VERSION=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_cli=$(grep -E '^ARG WP_CLI_VERSION=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_url=$(grep -E '^ARG WORDPRESS_DOWNLOAD_URL=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2-)
df_astra=$(grep -E '^ARG KADENCE_THEME_VERSION=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_astra_sites=$(grep -E '^ARG KADENCE_BLOCKS_VERSION=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_st=$(grep -E '^ARG STARTER_TEMPLATES_PLUGIN_VERSION=' "$ROOT/Dockerfile" | head -1 | cut -d= -f2)
df_debian=$(grep -E '^FROM debian:' "$ROOT/Dockerfile" | head -1 | sed 's/FROM debian://;s/-slim.*//')

check_eq "Dockerfile WORDPRESS_VERSION" "$WORDPRESS_VERSION" "$df_wp"
check_eq "Dockerfile WORDPRESS_RELEASE_PREFIX" "$WORDPRESS_RELEASE_PREFIX" "$df_prefix"
check_eq "Dockerfile PHP_VERSION" "$PHP_VERSION" "$df_php"
check_eq "Dockerfile WP_CLI_VERSION" "$WP_CLI_VERSION" "$df_cli"
check_eq "Dockerfile WORDPRESS_DOWNLOAD_URL" "$WORDPRESS_DOWNLOAD_URL" "$df_url"
check_eq "Dockerfile KADENCE_THEME_VERSION" "$KADENCE_THEME_VERSION" "$df_astra"
check_eq "Dockerfile KADENCE_BLOCKS_VERSION" "$KADENCE_BLOCKS_VERSION" "$df_astra_sites"
check_eq "Dockerfile STARTER_TEMPLATES_PLUGIN_VERSION" "$STARTER_TEMPLATES_PLUGIN_VERSION" "$df_st"
check_eq "Dockerfile DEBIAN_VERSION" "$DEBIAN_VERSION" "$df_debian"

mk_tag=$(grep -E '^TAG\s+\?=' "$ROOT/Makefile" | head -1 | awk '{print $3}')
if [[ "$mk_tag" != "$DOCKER_TAG" && "$mk_tag" != '$(DOCKER_TAG)' ]]; then
    err "Makefile TAG: expected '$DOCKER_TAG' or '\$(DOCKER_TAG)', got '$mk_tag'"
fi

compose_tag=$(grep -E 'WORDPRESS_TAG:-' "$ROOT/docker-compose.yml" | head -1 | sed 's/.*:-//' | tr -d '}')
check_eq "docker-compose default tag" "$DOCKER_TAG" "$compose_tag"

compose_mariadb=$(grep -E 'image: mariadb:' "$ROOT/docker-compose.yml" | head -1 | sed 's/.*mariadb://')
check_eq "docker-compose MariaDB version" "$MARIADB_VERSION" "$compose_mariadb"

gcb_wp=$(grep -E '_WORDPRESS_VERSION:' "$ROOT/cloudbuild.yaml" | head -1 | awk '{print $2}')
check_eq "cloudbuild WORDPRESS_VERSION" "$WORDPRESS_VERSION" "$gcb_wp"

if (( errors == 0 )); then
    echo "OK: build manifest consistent (Debian ${DEBIAN_VERSION}, WordPress ${WORDPRESS_VERSION}, PHP ${PHP_VERSION}, tag ${DOCKER_TAG})"
    exit 0
fi

echo ""
echo "Found $errors inconsistency(ies)."
exit 1
