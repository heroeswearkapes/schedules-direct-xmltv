#!/bin/bash

set -euo pipefail

DEFAULT_LINEUPS="USA-0000001-CUSTOM,USA-DITV505-X,USA-MI21464-X,USA-YOUTUBE-X"

SD_FETCH_DAYS="${SD_FETCH_DAYS:-2}"
SD_LINEUPS="${SD_LINEUPS:-$DEFAULT_LINEUPS}"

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
echo "[INFO] Lineups: ${SD_LINEUPS}"
echo

# ---------------------------------------------------------------------------
# Create Schedules Direct configuration
# ---------------------------------------------------------------------------

cat > /var/www/html/tv_grab_zz_sdjson.conf <<EOF
cache=/var/www/html/tv_grab_zz_sdjson.cache
channel-id-format=default
previously-shown-format=date
username=${SD_USERNAME}
password=${SD_PASSWORD}
mode=lineup
EOF

IFS=',' read -ra LINEUP_ARRAY <<< "${SD_LINEUPS}"

for lineup in "${LINEUP_ARRAY[@]}"; do
    lineup="$(echo "$lineup" | xargs)"

    if [[ -n "$lineup" ]]; then
        echo "[INFO] Adding lineup: ${lineup}"
        echo "lineup=${lineup}" >> /var/www/html/tv_grab_zz_sdjson.conf
    fi
done

# ---------------------------------------------------------------------------
# Clear stale cache before initial synchronization
# ---------------------------------------------------------------------------

rm -f /var/www/html/tv_grab_zz_sdjson.cache

# ---------------------------------------------------------------------------
# Initial XMLTV synchronization
# ---------------------------------------------------------------------------

/fetch_json.sh

# ---------------------------------------------------------------------------
# Configure cron
#
# Cron runs in a separate environment, so preserve the runtime variables.
# ---------------------------------------------------------------------------

printenv > /etc/environment
crontab /etc/cron.d/tvgrab-cron

echo "[INFO] Starting cron..."
service cron start

# ---------------------------------------------------------------------------
# Start nginx
# ---------------------------------------------------------------------------

echo "[INFO] XMLTV available at /tvxml.xml"
echo "[INFO] Starting nginx..."

exec nginx -g 'daemon off;'