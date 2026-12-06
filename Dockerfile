# Wishthis - Official optimized docker image
FROM php:8.3-apache-trixie AS builder

# Branch or tag to build from wishthis/wishthis
ARG WISHTHIS_GIT_REF=stable

# System configuration and dependency installation in a single layer
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    git \
    libfreetype6-dev \
    libicu-dev \
    libjpeg62-turbo-dev \
    libpng-dev \
    sendmail \
    tzdata \
    zlib1g-dev \
  && rm -rf /var/lib/apt/lists/* \
  && a2enmod rewrite \
  # PHP extensions configuration and installation in the same layer
  && docker-php-ext-configure intl \
  && docker-php-ext-install -j"$(nproc)" exif gettext iconv intl mysqli pdo pdo_mysql \
  && docker-php-ext-configure gd --with-freetype=/usr/include/ --with-jpeg=/usr/include/ \
  && docker-php-ext-install -j"$(nproc)" gd \
  # Sendmail configuration
  && echo "sendmail_path=/usr/sbin/sendmail -t -i" >> /usr/local/etc/php/conf.d/sendmail.ini \
  # Timezone configuration
  && ln -snf /usr/share/zoneinfo/Europe/Paris /etc/localtime \
  && echo "Europe/Paris" > /etc/timezone \
  # Apache configuration
  && echo "ServerName localhost" >> /etc/apache2/apache2.conf

# Environment configuration
ENV WISHTHIS_INSTALL=/var/www/html
ENV WISHTHIS_CONFIG=/var/www/html/src/config/

# Copy and enable Apache configuration
COPY config/wishthis.conf /etc/apache2/sites-available/wishthis.conf
RUN a2ensite wishthis.conf

# Clone the selected branch or tag of the Wishthis project
WORKDIR $WISHTHIS_INSTALL
ARG WISHTHIS_GIT_REF_PATH
ARG WISHTHIS_GIT_REVISION
RUN git config --global --add safe.directory "$WISHTHIS_INSTALL" \
    && if [ -n "$WISHTHIS_GIT_REVISION" ]; then \
      git init . \
      && git remote add origin https://github.com/wishthis/wishthis.git \
      && git fetch --depth 1 origin "$WISHTHIS_GIT_REF_PATH" \
      && git checkout --detach FETCH_HEAD \
      && test "$(git rev-parse HEAD)" = "$WISHTHIS_GIT_REVISION"; \
    else \
      git clone --depth 1 --branch "$WISHTHIS_GIT_REF" https://github.com/wishthis/wishthis.git .; \
    fi

# Prepare entrypoint script
COPY script/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Final image build
FROM php:8.3-apache-trixie

# Build arguments are stage-specific
ARG WISHTHIS_GIT_REF=stable

# Environment variables
ENV WISHTHIS_INSTALL=/var/www/html
ENV WISHTHIS_CONFIG=/var/www/html/src/config/
ENV TZ=Europe/Paris

# Metadata
LABEL maintainer="hiob <50a7f360-a150-43e4-8aa0-5e837f6c061c@corbeille.xyz>"
LABEL author="hiob <50a7f360-a150-43e4-8aa0-5e837f6c061c@corbeille.xyz>"
LABEL description="PHP 8.3 / Apache 2 / Wishthis (${WISHTHIS_GIT_REF})"

# Install minimal required packages for runtime
RUN apt-get update && apt-get install -y --no-install-recommends \
    sendmail \
    tzdata \
    sudo \
    libicu-dev \
    libpng-dev \
    libjpeg62-turbo-dev \
    libfreetype6-dev \
  && rm -rf /var/lib/apt/lists/* \
  # Apache configuration
  && a2enmod rewrite \
  # Sendmail configuration
  && echo "sendmail_path=/usr/sbin/sendmail -t -i" >> /usr/local/etc/php/conf.d/sendmail.ini \
  # Timezone configuration
  && ln -snf /usr/share/zoneinfo/$TZ /etc/localtime

# Copy PHP extensions and Apache configuration from build stage
COPY --from=builder /usr/local/lib/php/extensions/ /usr/local/lib/php/extensions/
COPY --from=builder /usr/local/etc/php/conf.d/ /usr/local/etc/php/conf.d/
COPY --from=builder /etc/apache2/sites-available/wishthis.conf /etc/apache2/sites-available/
COPY --from=builder /etc/apache2/apache2.conf /etc/apache2/
RUN a2ensite wishthis.conf

# Copy application source code
COPY --from=builder $WISHTHIS_INSTALL $WISHTHIS_INSTALL
COPY --from=builder /usr/local/bin/entrypoint.sh /usr/local/bin/

# Set appropriate permissions
RUN chown -R www-data:www-data $WISHTHIS_INSTALL

# Add www-data to sudoers
RUN adduser www-data sudo
RUN echo '%sudo ALL=(ALL) NOPASSWD:ALL' >> /etc/sudoers

# Configure volume for config files
VOLUME $WISHTHIS_CONFIG

# Expose HTTP port
EXPOSE 80

# Use www-data as default user
USER www-data

# Entrypoint and default command
ENTRYPOINT ["sh", "/usr/local/bin/entrypoint.sh"]
CMD ["/usr/sbin/apache2ctl", "-D", "FOREGROUND"]