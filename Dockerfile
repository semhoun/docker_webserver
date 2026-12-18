ARG FRANKENPHP_VERSION=1.14.2
FROM dunglas/frankenphp:${FRANKENPHP_VERSION}-builder-php8.6-trixie AS frankenphp-builder

# Copy xcaddy in the builder image
COPY --from=caddy:builder /usr/bin/xcaddy /usr/bin/xcaddy

# CGO must be enabled to build FrankenPHP
RUN CGO_ENABLED=1 \
    XCADDY_SETCAP=1 \
    XCADDY_GO_BUILD_FLAGS="-ldflags='-w -s' -tags=nobadger,nomysql,nopgx" \
    CGO_CFLAGS=$(php-config --includes) \
    CGO_LDFLAGS="$(php-config --ldflags) $(php-config --libs)" \
    xcaddy build \
        --output /usr/local/bin/frankenphp \
        --with github.com/dunglas/frankenphp=./ \
        --with github.com/dunglas/frankenphp/caddy=./caddy/ \
        --with github.com/dunglas/caddy-cbrotli \
        # Mercure and Vulcain are included in the official build, but feel free to remove them
        --with github.com/dunglas/mercure/caddy \
        --with github.com/dunglas/vulcain/caddy \
        # Add extra Caddy modules here
        --with github.com/caddyserver/transform-encoder

FROM dunglas/frankenphp:${FRANKENPHP_VERSION}-php8.6-trixie

COPY --from=frankenphp-builder /usr/local/bin/frankenphp /usr/local/bin/frankenphp

ENV DEBIAN_FRONTEND=noninteractive
ENV TERM=linux

RUN apt-get update -y \
  && apt-get install -y --no-install-recommends curl wget ca-certificates bash dos2unix git unzip gpg \
    iputils-ping iproute2 less vim \
    locales aspell-fr \
    imagemagick graphicsmagick exiftran libmemcached11 \
  \
# Dev packages \
  && apt-get install -y libmagickwand-dev libmemcached-dev zlib1g-dev \
  \
  \
# Configure locales \
  && sed \
    -e 's/# fr_FR.UTF-8 UTF-8/fr_FR.UTF-8 UTF-8/' \
    -e 's/# en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' \
    -i /etc/locale.gen \
  && /usr/sbin/locale-gen en_US.UTF-8 \
  \
  \
# Install php addons \
  && install-php-extensions bcmath bz2 curl exif gd gmp intl mbstring opcache pcntl \
  mysqli pdo_mysql pdo_pgsql pdo_sqlite ldap sodium xsl zip \
  \
# Build PECL extensions directly because PHP 8.6 ships without the pecl CLI
  && docker-php-source extract \
  && fetch_ext() { \
       mkdir "/usr/src/php/ext/$1" \
       && curl -fsSL "$2" -o /tmp/ext.tgz \
       && tar -xzf /tmp/ext.tgz --strip-components=1 -C "/usr/src/php/ext/$1"; \
     } \
  && fetch_ext opentelemetry https://pecl.php.net/get/opentelemetry-1.5.0.tgz \
# Pin PHP 8.6 fixes until stable releases are available
  && fetch_ext redis https://pecl.php.net/get/redis-6.4.0RC3.tgz \
  && fetch_ext memcached https://github.com/php-memcached-dev/php-memcached/archive/f9c47538335df2040a0c2fc2a838ca65e59084fa.tar.gz \
  && fetch_ext apcu https://github.com/krakjoe/apcu/archive/5f76aa6322da038885e4eeb2b59f9708a4266206.tar.gz \
  && fetch_ext imagick https://github.com/Imagick/imagick/archive/6e058f221ce6e51173608b99da6e47e45b621934.tar.gz \
  && docker-php-ext-install -j"$(nproc)" redis memcached apcu opentelemetry imagick \
  && docker-php-source delete \
  \
  \
# Install composer \
  && cd /tmp \
  && php -r "copy('https://getcomposer.org/installer', 'composer-setup.php');" \
  && php composer-setup.php \
  && install composer.phar /usr/bin/composer \
  \
  \
# Install ember
  && EMBER_LATEST_TAG=$(curl -fsSL https://api.github.com/repos/alexandre-daubois/ember/releases/latest | grep '"tag_name"' | head -1 | sed 's/.*"tag_name": *"//;s/".*//') \
  && curl -fsSL -o /tmp/ember.tar.gz https://github.com/alexandre-daubois/ember/releases/download/${EMBER_LATEST_TAG}/ember_${EMBER_LATEST_TAG#v}_linux_amd64.tar.gz \
  && tar -xzf  /tmp/ember.tar.gz -C /tmp \
  && install ember /usr/local/bin/ \
  \
  \
# Clean \
  && apt-get -y purge libmagickwand-dev libmemcached-dev zlib1g-dev \
  && apt-get -y autoremove \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* /usr/share/doc/*

# Copy rootfs
COPY rootfs /

RUN mkdir -p /var/www \
  && chown -R www-data:www-data /var/www \
  && usermod www-data -s /bin/bash -d /var/www
  
# Manage permissions
RUN mkdir -p \
    /config/caddy \
    /data/caddy \
    /etc/caddy \
    /usr/share/caddy \
  && touch /etc/caddy/Caddyfile \
  && chown -R www-data:www-data \
    /config/caddy \
    /data/caddy \
    /etc/caddy \
    /usr/share/caddy \
    /usr/local/etc \
  && chmod +x /opt/bin/* \
  && setcap -r /usr/local/bin/frankenphp

# Encoding fix
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Default env values
ENV DEBUG_MODE="false"
ENV ENABLE_LETSENCRYPT="false"
ENV ACME_EMAIL=""
ENV QUEUE_WORKERS="2"

# Volume
VOLUME ["/www"]
WORKDIR "/www"

#Expose port
EXPOSE 80 443

# User
USER www-data

# Docker starting params
CMD ["/usr/local/bin/frankenphp", "run", "--config", "/etc/caddy/Caddyfile"]
ENTRYPOINT ["/opt/bin/entrypoint.sh"]
