<div align="center">

# ABS Technology CMS powered by WordPress
### Production-ready WordPress Docker solution

<p>
  <img src="https://img.shields.io/badge/WordPress-7.0-21759B?style=for-the-badge&logo=wordpress&logoColor=white" alt="WordPress Version"/>
  <img src="https://img.shields.io/badge/PHP-8.4-777BB4?style=for-the-badge&logo=php&logoColor=white" alt="PHP Version"/>
  <img src="https://img.shields.io/badge/MariaDB-11.7.2-003545?style=for-the-badge&logo=mariadb&logoColor=white" alt="MariaDB Version"/>
  <img src="https://img.shields.io/badge/License-GPL_v2-blue.svg?style=for-the-badge" alt="License"/>
</p>

</div>

---

## Quick Start

```bash
cp env.example .env
# Edit .env — change all default passwords
mkdir -p data/wordpress data/wordpress-backups
chown -R 1000:1000 data/wordpress data/wordpress-backups
make build   # or pull abstechnology/wordpress-standard:7.0-r1
make up
```

Open http://localhost/wp-admin and log in with credentials from `.env`.

---

## Architecture

```
versions.lock          ← single source of truth (WP version, PHP, Docker tag)
Dockerfile             ← Debian 12 + Apache + PHP 8.4 + WP-CLI
  └─ wordpress-downloader stage → download wordpress.org tarball
  └─ final stage → bake source + configs
docker-compose.yml     ← MariaDB 11.7.2 + WordPress app
scripts/
  entrypoint.sh        ← bootstrap orchestrator
  wordpress-run.sh     ← WP cron + PHP-FPM + Apache
  setup/wordpress.sh   ← install / upgrade / wp-config generation
  verify-*.sh          ← build manifest + layout validation
config/
  apache/              ← vhost with WordPress rewrite + security blocks
  php/                 ← PHP-FPM tuning
```

### Data volumes

| Host path | Container path | Purpose |
|-----------|----------------|---------|
| `./data/wordpress` | `/var/www/html` | WordPress core + `wp-content/` |
| `./data/wordpress-backups` | `/var/www/wordpress-backups` | Upgrade snapshots |

On first start, WordPress core is copied from `/opt/wordpress-source` (baked in image) to the bind volume. Subsequent upgrades replace core files while preserving `wp-content/` and `wp-config.php`.

---

## Version pinning

Edit `versions.lock`, then rebuild:

```makefile
WORDPRESS_VERSION := 7.0
WORDPRESS_DOWNLOAD_URL := https://wordpress.org/wordpress-7.0.zip
PHP_VERSION := 8.4
DOCKER_TAG := 7.0-r1
```

Run `./scripts/verify-build-manifest.sh` before build — it checks consistency across Dockerfile, Makefile, and docker-compose.

---

## Build & deploy

| Target | Command |
|--------|---------|
| Local build | `make build` |
| Local run | `make up` |
| Docker Hub (Scout gate) | `make push` |
| GCP Marketplace | `./scripts/utils/gcb-submit.sh` |

Image: `abstechnology/wordpress-standard:7.0-r1`

---

## Environment variables

See `env.example` for full list. Key variables:

| Variable | Description |
|----------|-------------|
| `WORDPRESS_USERNAME` | Admin username |
| `WORDPRESS_PASSWORD` | Admin password |
| `WORDPRESS_SITE_TITLE` | Site title |
| `WORDPRESS_AUTO_DB_UPGRADE` | Auto-run DB upgrade on core update (`yes`/`no`) |
| `WORDPRESS_REVERSEPROXY` | Behind load balancer (`yes`/`no`) |
| `WORDPRESS_SSLPROXY` | SSL terminated at proxy (`yes`/`no`) |

---

## Upgrade flow

When a new image contains a newer WordPress version than the bind volume:

1. Pre-flight checks (disk, DB connectivity)
2. Database snapshot (mysqldump → gzip)
3. Code snapshot (tar.gz)
4. Replace core via `rsync` (preserves `wp-content/`, `wp-config.php`)
5. If `WORDPRESS_AUTO_DB_UPGRADE=yes` → `wp core update-db`
6. On failure → automatic rollback from snapshot

---

## Custom init scripts

Drop scripts into `scripts/post-init.d/` (mounted as `/docker-entrypoint-init.d/`):

- `*.sh` — shell scripts
- `*.php` — PHP scripts
- `*.sql` / `*.sql.gz` — MariaDB imports

Runs once on first container start (marker: `.absi_scripts_initialized`).

---

## License

WordPress core is licensed under GPL v2+. See [LICENSE](LICENSE) and [LICENSE-INFORMATION.md](LICENSE-INFORMATION.md).
