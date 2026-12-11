FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    SD_FETCH_DAYS=2 \
    SD_FETCH_TIMEOUT=1800 \
    SD_FETCH_RETRIES=3 \
    SD_FETCH_RETRY_DELAY=60 \
    SD_FETCH_KILL_AFTER=30

# Install runtime dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    cron \
    nginx \
    xmltv-util \
    libxml2-utils \
    util-linux \
    tini \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Install restricted nginx configuration
RUN rm -f /etc/nginx/sites-enabled/default

COPY nginx.conf /etc/nginx/conf.d/schedules-direct-xmltv.conf

# Create cron log
RUN touch /var/log/cron.log \
    && chmod 0666 /var/log/cron.log

# Install scheduled Schedules Direct refresh job
COPY tvgrab-cron /etc/cron.d/tvgrab-cron

RUN chmod 0644 /etc/cron.d/tvgrab-cron

# Install runtime scripts
COPY start.sh /start.sh
COPY fetch_json.sh /fetch_json.sh

RUN chmod +x \
    /start.sh \
    /fetch_json.sh

# XMLTV is served by nginx on port 80
EXPOSE 80

# Persistent XMLTV/config data
VOLUME ["/var/www/html"]

ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/start.sh"]
