#!/bin/bash

set -euo pipefail

SD_FETCH_DAYS="${SD_FETCH_DAYS:-2}"
SD_LINEUPS="${SD_LINEUPS:-}"

# ---------------------------------------------------------------------------
# Validate required configuration
# ---------------------------------------------------------------------------

if [[ -z "${SD_USERNAME:-}" ]]; then
    echo "[ERROR] SD_USERNAME is required."
    exit 1
fi

if [[ -z "${SD_PASSWORD:-}" ]]; then
    echo "[ERROR] SD_PASSWORD is required."
    exit 1
fi

echo "[INFO] Schedules Direct XMLTV"
echo "[INFO] Fetch days: ${SD_FETCH_DAYS}"

if [[ -n "${SD_LINEUPS}" ]]; then
    echo "[INFO] Lineups: ${SD_LINEUPS}"
else
    echo "[INFO] No Schedules Direct lineup configured."
    echo "[INFO] Starting in setup mode."
fi

echo

# ---------------------------------------------------------------------------
# Configure system timezone
# ---------------------------------------------------------------------------

if [[ -n "${TZ:-}" ]]; then
    if [[ "${TZ}" == /* || "${TZ}" == *..* || ! -f "/usr/share/zoneinfo/${TZ}" ]]; then
        echo "[ERROR] Invalid timezone: ${TZ}"
        exit 1
    fi

    if ! cmp -s "/usr/share/zoneinfo/${TZ}" /etc/localtime; then
        ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime
    fi

    printf '%s\n' "${TZ}" > /etc/timezone

    echo "[INFO] System timezone configured: ${TZ}"
else
    echo "[INFO] Using existing system timezone."
fi

# ---------------------------------------------------------------------------
# Create Schedules Direct configuration
# ---------------------------------------------------------------------------

# Restrict access before writing credentials.
touch /var/www/html/tv_grab_zz_sdjson.conf
chmod 0600 /var/www/html/tv_grab_zz_sdjson.conf

cat > /var/www/html/tv_grab_zz_sdjson.conf <<EOF
cache=/var/www/html/tv_grab_zz_sdjson.cache
channel-id-format=default
previously-shown-format=date
username=${SD_USERNAME}
password=${SD_PASSWORD}
mode=lineup
EOF

# ---------------------------------------------------------------------------
# Add configured lineups
# ---------------------------------------------------------------------------

if [[ -n "${SD_LINEUPS}" ]]; then
    IFS=',' read -ra LINEUP_ARRAY <<< "${SD_LINEUPS}"

    for lineup in "${LINEUP_ARRAY[@]}"; do
        lineup="$(echo "$lineup" | xargs)"

        if [[ -n "$lineup" ]]; then
            echo "[INFO] Adding lineup: ${lineup}"
            echo "lineup=${lineup}" >> /var/www/html/tv_grab_zz_sdjson.conf
        fi
    done
fi

# ---------------------------------------------------------------------------
# Initial XMLTV synchronization
# ---------------------------------------------------------------------------

if [[ -n "${SD_LINEUPS}" ]]; then
    echo "[INFO] Preserving Schedules Direct cache."
    echo "[INFO] Cache validation and expiration are managed by the XMLTV grabber."

    echo "[INFO] Initial XMLTV synchronization will run in the background."
else
    echo "[INFO] Initial XMLTV synchronization skipped."
    echo "[INFO] No lineup is configured yet."
    echo
    echo "[INFO] To discover or configure your Schedules Direct lineup, run:"
    echo
    echo "docker exec -it <container-name> \\"
    echo "  tv_grab_zz_sdjson \\"
    echo "  --configure \\"
    echo "  --config-file /tmp/sdjson-setup.conf"
    echo
    echo "[INFO] After discovering the lineup ID, set SD_LINEUPS and restart the container."
fi

# ---------------------------------------------------------------------------
# Configure cron
#
# Cron runs in a separate environment, so preserve the runtime variables.
# ---------------------------------------------------------------------------

if [[ -n "${SD_LINEUPS}" ]]; then
    # Export only the settings required by scheduled synchronization.
    (
        umask 077
        cat > /etc/environment <<EOF
SD_FETCH_DAYS=${SD_FETCH_DAYS}
SD_FETCH_TIMEOUT=${SD_FETCH_TIMEOUT:-1800}
SD_FETCH_RETRIES=${SD_FETCH_RETRIES:-3}
SD_FETCH_RETRY_DELAY=${SD_FETCH_RETRY_DELAY:-60}
SD_FETCH_KILL_AFTER=${SD_FETCH_KILL_AFTER:-30}
EOF
    )
    chmod 0600 /etc/environment
    crontab /etc/tvgrab-cron

    echo "[INFO] Starting cron..."
    service cron start
else
    echo "[INFO] Cron disabled while running in setup mode."
fi

# ---------------------------------------------------------------------------
# Launch initial XMLTV synchronization
# ---------------------------------------------------------------------------

if [[ -n "${SD_LINEUPS}" ]]; then
    echo "[INFO] Launching background XMLTV synchronization..."

    (
        if /fetch_json.sh; then
            echo "[INFO] Initial synchronization finished."
        else
            FETCH_EXIT_CODE=$?
            echo "[WARN] Initial synchronization failed (exit code ${FETCH_EXIT_CODE})."
            echo "[WARN] Existing XMLTV guide will remain available if present."
            echo "[WARN] The next scheduled synchronization will retry."
        fi
    ) &
fi

# ---------------------------------------------------------------------------
# Start nginx
# ---------------------------------------------------------------------------

echo "[INFO] XMLTV available at /tvxml.xml"
echo "[INFO] Starting nginx..."

exec nginx -g 'daemon off;'