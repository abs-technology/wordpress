FROM debian:13-slim AS base

ARG WORDPRESS_VERSION=7.0
ARG WORDPRESS_RELEASE_PREFIX=7.0
ARG WORDPRESS_DOWNLOAD_URL=https://wordpress.org/wordpress-7.0.zip
ARG KADENCE_THEME_VERSION=1.5.1
ARG KADENCE_BLOCKS_VERSION=3.7.8
ARG STARTER_TEMPLATES_PLUGIN_VERSION=4.6.3
ARG ELEMENTOR_VERSION=4.1.4
ARG WPFORMS_LITE_VERSION=1.10.2.1
ARG HEADER_FOOTER_ELEMENTOR_VERSION=2.9.0
ARG SUREFORMS_VERSION=2.12.0
ARG WP_CLI_VERSION=2.11.0
ARG PHP_VERSION=8.4
ARG APACHE_VERSION=2.4
ARG APP_USER=absiuser
ARG APP_GROUP=absiuser
ARG APP_UID=1000
ARG APP_GID=1000

ENV APACHE_RUN_DIR=/var/run/apache2
ENV PHP_VERSION=$PHP_VERSION
ENV APP_USER=$APP_USER
ENV APP_GROUP=$APP_GROUP
ENV DEBIAN_FRONTEND=noninteractive

RUN . /etc/os-release \
    && echo "deb http://security.debian.org/ ${VERSION_CODENAME}-security main contrib non-free non-free-firmware" >> /etc/apt/sources.list \
    && apt-get update \
    && apt-get upgrade -y \
    && apt-get install -y --no-install-recommends \
    ca-certificates \
    lsb-release \
    wget \
    gnupg2 \
    && wget -O /etc/apt/trusted.gpg.d/php.gpg https://packages.sury.org/php/apt.gpg \
    && echo "deb https://packages.sury.org/php/ $(lsb_release -sc) main" > /etc/apt/sources.list.d/php.list \
    && apt-get update

RUN apt-get install -y --no-install-recommends \
    apache2 \
    apache2-utils \
    php${PHP_VERSION} \
    libapache2-mod-php${PHP_VERSION} \
    php${PHP_VERSION}-fpm \
    php${PHP_VERSION}-mysql \
    php${PHP_VERSION}-mysqlnd \
    php${PHP_VERSION}-cli \
    php${PHP_VERSION}-common \
    php${PHP_VERSION}-curl \
    php${PHP_VERSION}-gd \
    php${PHP_VERSION}-intl \
    php${PHP_VERSION}-mbstring \
    php${PHP_VERSION}-xml \
    php${PHP_VERSION}-zip \
    php${PHP_VERSION}-soap \
    php${PHP_VERSION}-opcache \
    php${PHP_VERSION}-mysqli \
    php${PHP_VERSION}-pdo \
    php${PHP_VERSION}-pdo-mysql \
    php${PHP_VERSION}-apcu \
    php${PHP_VERSION}-imagick \
    imagemagick \
    libapache2-mod-security2 \
    modsecurity-crs \
    cron \
    locales \
    mariadb-client \
    curl \
    acl \
    ssl-cert \
    openssl \
    unzip \
    rsync \
    libcap2-bin \
    && apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/* \
    && apt-get clean

RUN apt-get update \
    && apt-get install -y --no-install-recommends --only-upgrade \
        openssl \
        libssl3t64 \
        libnghttp2-14 \
        modsecurity-crs \
        locales \
        dpkg \
    && rm -rf /var/lib/apt/lists/* \
    && apt-get clean

RUN apt-get autoremove -y \
    && apt-get autoclean -y

RUN curl -fsSL "https://github.com/wp-cli/wp-cli/releases/download/v${WP_CLI_VERSION}/wp-cli-${WP_CLI_VERSION}.phar" \
        -o /usr/local/bin/wp \
    && chmod +x /usr/local/bin/wp \
    && wp --allow-root --version

RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && \
    locale-gen && \
    update-locale LANG=en_US.UTF-8

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

RUN phpenmod mysqli pdo pdo_mysql opcache apcu imagick

RUN groupadd -g $APP_GID $APP_GROUP 2>/dev/null || true \
    && id -u $APP_USER >/dev/null 2>&1 || useradd -u $APP_UID -g $APP_GID -m -s /bin/bash $APP_USER \
    && usermod -a -G crontab $APP_USER 2>/dev/null || true

RUN mkdir -p /var/www/html \
           /var/www/wordpress-backups \
           /var/log/apache2 \
           /var/run/apache2 \
           /var/run/php \
           /var/lock/apache2 \
           /scripts/ \
           /scripts/lib/ \
           /scripts/setup/ \
           /docker-entrypoint-init.d/

RUN chown -R $APP_USER:$APP_GROUP /var/log/apache2 \
    && chown -R $APP_USER:$APP_GROUP /var/run/apache2 \
    && chown -R $APP_USER:$APP_GROUP /var/lock/apache2 \
    && chmod -R 755 /var/log/apache2 \
    && chmod -R 755 /var/run/apache2 \
    && chmod -R 755 /var/lock/apache2 \
    && touch /var/log/apache2/access.log \
    && touch /var/log/apache2/error.log \
    && touch /var/log/apache2/other_vhosts_access.log \
    && chown $APP_USER:$APP_GROUP /var/log/apache2/access.log \
    && chown $APP_USER:$APP_GROUP /var/log/apache2/error.log \
    && chown $APP_USER:$APP_GROUP /var/log/apache2/other_vhosts_access.log \
    && chmod 644 /var/log/apache2/access.log \
    && chmod 644 /var/log/apache2/error.log \
    && chmod 644 /var/log/apache2/other_vhosts_access.log

COPY scripts/entrypoint.sh /scripts/entrypoint.sh
COPY scripts/wordpress-run.sh /scripts/wordpress-run.sh
COPY scripts/verify-wordpress-layout.sh /scripts/verify-wordpress-layout.sh
COPY scripts/setup/ /scripts/setup/
COPY scripts/lib/ /scripts/lib/
COPY scripts/post-init.d/ /docker-entrypoint-init.d/
RUN chmod +x /scripts/verify-wordpress-layout.sh

# ================================
# WordPress download stage
# ================================
FROM base AS wordpress-downloader

ARG WORDPRESS_VERSION
ARG WORDPRESS_RELEASE_PREFIX
ARG WORDPRESS_DOWNLOAD_URL

RUN curl -fsSL "${WORDPRESS_DOWNLOAD_URL}" -o /tmp/wordpress.zip \
    && mkdir -p /opt/wordpress-source \
    && unzip -q /tmp/wordpress.zip -d /tmp \
    && cp -a /tmp/wordpress/. /opt/wordpress-source/ \
    && rm -rf /tmp/wordpress.zip /tmp/wordpress \
    && WORDPRESS_VERSION="${WORDPRESS_VERSION}" WORDPRESS_RELEASE_PREFIX="${WORDPRESS_RELEASE_PREFIX}" \
       bash /scripts/verify-wordpress-layout.sh /opt/wordpress-source

# ================================
# Kadence theme + plugins (pre-baked for Coffee House demo import)
# ================================
FROM base AS wordpress-prebuilt

ARG KADENCE_THEME_VERSION
ARG KADENCE_BLOCKS_VERSION
ARG STARTER_TEMPLATES_PLUGIN_VERSION
ARG ELEMENTOR_VERSION
ARG WPFORMS_LITE_VERSION
ARG HEADER_FOOTER_ELEMENTOR_VERSION
ARG SUREFORMS_VERSION

RUN set -eux; \
    download_plugin() { \
        curl -fsSL "https://downloads.wordpress.org/plugin/${1}.${2}.zip" -o "/tmp/${1}.zip"; \
        unzip -q "/tmp/${1}.zip" -d /opt/wordpress-prebuilt/plugins; \
        rm -f "/tmp/${1}.zip"; \
        test -d "/opt/wordpress-prebuilt/plugins/${1}"; \
    }; \
    curl -fsSL "https://downloads.wordpress.org/theme/kadence.${KADENCE_THEME_VERSION}.zip" -o /tmp/kadence.zip \
    && mkdir -p /opt/wordpress-prebuilt/themes /opt/wordpress-prebuilt/plugins \
    && unzip -q /tmp/kadence.zip -d /opt/wordpress-prebuilt/themes \
    && rm -f /tmp/kadence.zip \
    && test -d /opt/wordpress-prebuilt/themes/kadence \
    && curl -fsSL "https://downloads.wordpress.org/plugin/kadence-blocks.${KADENCE_BLOCKS_VERSION}.zip" -o /tmp/kadence-blocks.zip \
    && unzip -q /tmp/kadence-blocks.zip -d /opt/wordpress-prebuilt/plugins \
    && rm -f /tmp/kadence-blocks.zip \
    && test -d /opt/wordpress-prebuilt/plugins/kadence-blocks \
    && curl -fsSL "https://downloads.wordpress.org/plugin/astra-sites.${STARTER_TEMPLATES_PLUGIN_VERSION}.zip" -o /tmp/astra-sites.zip \
    && unzip -q /tmp/astra-sites.zip -d /opt/wordpress-prebuilt/plugins \
    && rm -f /tmp/astra-sites.zip \
    && test -d /opt/wordpress-prebuilt/plugins/astra-sites \
    && download_plugin elementor "${ELEMENTOR_VERSION}" \
    && download_plugin wpforms-lite "${WPFORMS_LITE_VERSION}" \
    && download_plugin header-footer-elementor "${HEADER_FOOTER_ELEMENTOR_VERSION}" \
    && download_plugin sureforms "${SUREFORMS_VERSION}"

# ================================
# Final stage
# ================================
FROM base AS final

ARG WORDPRESS_VERSION
ARG WORDPRESS_RELEASE_PREFIX
ARG KADENCE_THEME_VERSION
ARG KADENCE_BLOCKS_VERSION
ARG STARTER_TEMPLATES_PLUGIN_VERSION
ARG PHP_VERSION

LABEL org.opencontainers.image.version="${WORDPRESS_VERSION}" \
      ai.absi.debian.version="13" \
      ai.absi.wordpress.version="${WORDPRESS_VERSION}" \
      ai.absi.wordpress.release-prefix="${WORDPRESS_RELEASE_PREFIX}" \
      ai.absi.wordpress.php="${PHP_VERSION}" \
      ai.absi.wordpress.kadence-theme="${KADENCE_THEME_VERSION}" \
      ai.absi.wordpress.kadence-blocks="${KADENCE_BLOCKS_VERSION}" \
      ai.absi.wordpress.starter-templates="${STARTER_TEMPLATES_PLUGIN_VERSION}" \
      ai.absi.wordpress.demo="kadence-coffee-house-elementor"

ENV WORDPRESS_VERSION=${WORDPRESS_VERSION} \
    WORDPRESS_RELEASE_PREFIX=${WORDPRESS_RELEASE_PREFIX}

COPY --from=wordpress-downloader --chown=$APP_USER:$APP_GROUP /opt/wordpress-source /opt/wordpress-source
COPY --from=wordpress-prebuilt --chown=$APP_USER:$APP_GROUP /opt/wordpress-prebuilt /opt/wordpress-prebuilt

COPY config/apache/apache2.conf /etc/apache2/apache2.conf
COPY config/apache/sites/000-default.conf /etc/apache2/sites-available/000-default.conf
COPY config/apache/sites/000-default-ssl.conf /etc/apache2/sites-available/000-default-ssl.conf
COPY config/apache/conf/other-vhosts-access-log.conf /etc/apache2/conf-available/other-vhosts-access-log.conf
COPY config/apache/conf/wordpress-hardening.conf /etc/apache2/conf-available/wordpress-hardening.conf
COPY config/apache/conf/security2.conf /etc/apache2/conf-available/security2.conf
RUN a2ensite 000-default.conf \
    && a2ensite 000-default-ssl.conf \
    && a2enconf other-vhosts-access-log \
    && a2enconf security2 \
    && a2enconf wordpress-hardening \
    && a2enmod proxy_fcgi setenvif rewrite \
    && a2enmod mpm_prefork \
    && a2enmod ssl \
    && a2enmod headers \
    && a2enmod remoteip \
    && a2enmod security2 \
    && a2enmod unique_id

COPY config/php/php.ini /etc/php/${PHP_VERSION}/fpm/php.ini
COPY config/php/php.ini /etc/php/${PHP_VERSION}/apache2/php.ini
COPY config/php/pool.d/www.conf /etc/php/${PHP_VERSION}/fpm/pool.d/www.conf

RUN openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
        -subj "/C=VN/ST=HCM/L=HCM/O=ABSI/CN=localhost" \
        -addext "subjectAltName=DNS:localhost,DNS:*.localhost,IP:127.0.0.1,IP:0.0.0.0" \
        -keyout /etc/ssl/private/localhost.key \
        -out /etc/ssl/certs/localhost.crt \
    && cp /etc/ssl/certs/localhost.crt /usr/local/share/ca-certificates/wordpress-localhost.crt \
    && update-ca-certificates \
    && chmod 644 /etc/ssl/certs/localhost.crt \
    && chmod 640 /etc/ssl/private/localhost.key

RUN chown -R $APP_USER:$APP_GROUP /etc/apache2 \
    && chown -R $APP_USER:$APP_GROUP /etc/php/${PHP_VERSION}/fpm \
    && chown -R $APP_USER:$APP_GROUP /etc/php/${PHP_VERSION}/apache2 \
    && chown -R $APP_USER:$APP_GROUP /etc/ssl/certs \
    && chown -R $APP_USER:$APP_GROUP /etc/ssl/private \
    && chown $APP_USER:$APP_GROUP /var/run
RUN rm -f /etc/php/${PHP_VERSION}/cli/php.ini \
    && ln -s /etc/php/${PHP_VERSION}/fpm/php.ini /etc/php/${PHP_VERSION}/cli/php.ini

RUN ln -sf /dev/stdout /var/log/apache2/access.log \
    && ln -sf /dev/stderr /var/log/apache2/error.log \
    && ln -sf /dev/stdout /var/log/apache2/other_vhosts_access.log \
    && ln -sf /dev/stdout /var/log/php${PHP_VERSION}-fpm.log

RUN chown -R $APP_USER:$APP_GROUP /var/www/wordpress-backups \
    && chmod -R 775 /var/www/wordpress-backups \
    && chown -R $APP_USER:$APP_GROUP /var/run/php \
    && chmod -R 775 /var/run/php \
    && chown -R $APP_USER:$APP_GROUP /scripts \
    && find /scripts -type f -exec chmod +x {} + \
    && find /docker-entrypoint-init.d/ -type f -exec chmod +x {} +

RUN setcap 'cap_net_bind_service=+ep' /usr/sbin/apache2 \
    && getcap /usr/sbin/apache2

WORKDIR /var/www/html

USER $APP_USER:$APP_GROUP

EXPOSE 8080 8443

HEALTHCHECK --interval=30s --timeout=10s --start-period=90s --retries=5 \
    CMD curl -f http://localhost:8080/wp-login.php || exit 1

ENTRYPOINT ["/scripts/entrypoint.sh"]
CMD ["/scripts/wordpress-run.sh"]
