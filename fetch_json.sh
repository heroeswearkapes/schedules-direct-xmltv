#!/bin/bash

set -euo pipefail

SD_FETCH_DAYS="${SD_FETCH_DAYS:-2}"

CONFIG_FILE="/var/www/html/tv_grab_zz_sdjson.conf"
OUTPUT_FILE="/var/www/html/tvxml.xml"

echo "$(date '+%Y-%m-%d %H:%M:%S') - [SYNC] Starting Schedules Direct data fetch..."
echo "$(date '+%Y-%m-%d %H:%M:%S') - [SYNC] Fetching ${SD_FETCH_DAYS} day(s) of guide data..."

if [[ ! -f "${CONFIG_FILE}" ]]; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') - [ERROR] Config file not found: ${CONFIG_FILE}"
    exit 1
fi

/usr/bin/tv_grab_zz_sdjson \
    --config-file "${CONFIG_FILE}" \
    --output "${OUTPUT_FILE}" \
    --days "${SD_FETCH_DAYS}"

echo "$(date '+%Y-%m-%d %H:%M:%S') - [SYNC] Completed Schedules Direct data fetch."
echo "$(date '+%Y-%m-%d %H:%M:%S') - [SYNC] XMLTV output: ${OUTPUT_FILE}"