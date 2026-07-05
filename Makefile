# versions.lock = single source of truth for versions/tag

-include versions.lock

IMAGE     ?= abstechnology/wordpress-standard
TAG       ?= $(DOCKER_TAG)
ORG       ?= abstechnology
PLATFORMS ?= linux/amd64,linux/arm64
BUILDER   ?= scout-builder
NO_CACHE  ?= yes
SCOUT     := ./scripts/utils/docker-scout.sh
IMG_FULL  := $(IMAGE):$(TAG)

BUILD_ARGS ?= WORDPRESS_VERSION=$(WORDPRESS_VERSION) WORDPRESS_RELEASE_PREFIX=$(WORDPRESS_RELEASE_PREFIX) WORDPRESS_DOWNLOAD_URL=$(WORDPRESS_DOWNLOAD_URL) PHP_VERSION=$(PHP_VERSION) WP_CLI_VERSION=$(WP_CLI_VERSION) KADENCE_THEME_VERSION=$(KADENCE_THEME_VERSION) KADENCE_BLOCKS_VERSION=$(KADENCE_BLOCKS_VERSION) STARTER_TEMPLATES_PLUGIN_VERSION=$(STARTER_TEMPLATES_PLUGIN_VERSION) ELEMENTOR_VERSION=$(ELEMENTOR_VERSION) WPFORMS_LITE_VERSION=$(WPFORMS_LITE_VERSION) HEADER_FOOTER_ELEMENTOR_VERSION=$(HEADER_FOOTER_ELEMENTOR_VERSION) SUREFORMS_VERSION=$(SUREFORMS_VERSION)

HOST_ARCH := $(shell uname -m)
ifneq (,$(filter $(HOST_ARCH),arm64 aarch64))
    GATE_ARCH ?= linux/arm64
else
    GATE_ARCH ?= linux/amd64
endif

export IMAGE TAG ORG PLATFORMS BUILD_ARGS BUILDER NO_CACHE GATE_ARCH

DATA_DIRS   := data/wordpress data/wordpress-backups
APP_UID     ?= 1000
APP_GID     ?= 1000

.DEFAULT_GOAL := help

.PHONY: help build push scan policy fix login tag-latest start up down remove logs shell

help: ## Lệnh có sẵn
	@printf 'Image : %s\n' "$(IMG_FULL)"
	@printf 'Push  : %s (Scout gate → multi-arch)\n\n' "$(PLATFORMS)"
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z0-9._-]+:.*?## / {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Build local 1 arch (no cache; NO_CACHE=no to use layer cache)
	@./scripts/verify-build-manifest.sh
	DOCKER_BUILDKIT=1 docker build $(if $(filter yes,$(NO_CACHE)),--no-cache,) --pull \
		--build-arg WORDPRESS_VERSION=$(WORDPRESS_VERSION) \
		--build-arg WORDPRESS_RELEASE_PREFIX=$(WORDPRESS_RELEASE_PREFIX) \
		--build-arg WORDPRESS_DOWNLOAD_URL=$(WORDPRESS_DOWNLOAD_URL) \
		--build-arg PHP_VERSION=$(PHP_VERSION) \
		--build-arg WP_CLI_VERSION=$(WP_CLI_VERSION) \
		--build-arg KADENCE_THEME_VERSION=$(KADENCE_THEME_VERSION) \
		--build-arg KADENCE_BLOCKS_VERSION=$(KADENCE_BLOCKS_VERSION) \
		--build-arg STARTER_TEMPLATES_PLUGIN_VERSION=$(STARTER_TEMPLATES_PLUGIN_VERSION) \
		--build-arg ELEMENTOR_VERSION=$(ELEMENTOR_VERSION) \
		--build-arg WPFORMS_LITE_VERSION=$(WPFORMS_LITE_VERSION) \
		--build-arg HEADER_FOOTER_ELEMENTOR_VERSION=$(HEADER_FOOTER_ELEMENTOR_VERSION) \
		--build-arg SUREFORMS_VERSION=$(SUREFORMS_VERSION) \
		-t $(IMG_FULL) .

push: ## Scout scan + policy gate → multi-arch push Docker Hub
	@./scripts/verify-build-manifest.sh
	@$(SCOUT) release

scan: ## Scout quickview (CVE + policy tóm tắt)
	@$(SCOUT) quickview

policy: ## Scout policy gate (7 rules)
	@$(SCOUT) policy

fix: ## Scout gợi ý fix CVE / base image
	@$(SCOUT) recommendations

login: ## docker login
	@docker login

tag-latest: ## Gắn tag latest (multi-arch manifest)
	@docker buildx imagetools create $(IMG_FULL) --tag $(IMAGE):latest

start: ## Tạo thư mục data, cấp quyền, docker compose up -d
	@mkdir -p $(DATA_DIRS)
	@touch data/wordpress/.gitkeep data/wordpress-backups/.gitkeep
	-chown -R $(APP_UID):$(APP_GID) $(DATA_DIRS)
	@docker compose up -d

up: start ## Alias của start (tạo data + cấp quyền + up -d)

down: ## docker compose down (giữ data và DB volume)
	@docker compose down

remove: ## Stop, xoá MariaDB volume và toàn bộ data WordPress
	@docker compose down -v --remove-orphans
	@rm -rf $(DATA_DIRS)
	@mkdir -p $(DATA_DIRS)
	@touch data/wordpress/.gitkeep data/wordpress-backups/.gitkeep
	@printf '\033[33mRemoved containers, MariaDB volume, and WordPress data.\033[0m\n'

logs: ## Xem log wordpress
	@docker compose logs -f wordpress

shell: ## Vào shell container wordpress
	@docker compose exec wordpress bash
