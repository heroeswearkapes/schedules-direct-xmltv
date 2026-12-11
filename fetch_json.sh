#!/bin/bash

set -euo pipefail

SD_FETCH_DAYS="${SD_FETCH_DAYS:-2}"
SD_FETCH_TIMEOUT="${SD_FETCH_TIMEOUT:-1800}"
SD_FETCH_RETRIES="${SD_FETCH_RETRIES:-3}"
SD_FETCH_RETRY_DELAY="${SD_FETCH_RETRY_DELAY:-60}"
SD_FETCH_KILL_AFTER="${SD_FETCH_KILL_AFTER:-30}"

CONFIG_FILE="/var/www/html/tv_grab_zz_sdjson.conf"
OUTPUT_FILE="/var/www/html/tvxml.xml"
LOCK_FILE="/run/lock/schedules-direct-xmltv.lock"
TEMP_FILE=""

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------

log() {
    local level="$1"
    shift
    echo "$(date '+%Y-%m-%d %H:%M:%S') - [${level}] $*"
}

# ---------------------------------------------------------------------------
# Temporary file cleanup
# ---------------------------------------------------------------------------

cleanup() {
    if [[ -n "${TEMP_FILE}" && -f "${TEMP_FILE}" ]]; then
        rm -f -- "${TEMP_FILE}"
    fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ---------------------------------------------------------------------------
# Acquire exclusive synchronization lock
# ---------------------------------------------------------------------------

mkdir -p "$(dirname "${LOCK_FILE}")"

exec 9>"${LOCK_FILE}"

if flock -n -E 75 9; then
    log SYNC "Exclusive synchronization lock acquired."
else
    LOCK_EXIT_CODE=$?

    if (( LOCK_EXIT_CODE == 75 )); then
        log WARN "Another synchronization is already running. Skipping this execution."
        exit 0
    fi

    log ERROR "Unable to acquire synchronization lock (exit code ${LOCK_EXIT_CODE})."
    exit "${LOCK_EXIT_CODE}"
fi

# ---------------------------------------------------------------------------
# Remove abandoned temporary files from previous synchronizations
# ---------------------------------------------------------------------------

# The exclusive lock is held, so no other synchronization in this
# container can be actively writing these temporary files.
for stale_file in "${OUTPUT_FILE}".tmp.*; do
    if [[ -f "${stale_file}" && ! -L "${stale_file}" ]]; then
        log WARN "Removing abandoned temporary XMLTV file: ${stale_file}"
        rm -f -- "${stale_file}"
    fi
done

# ---------------------------------------------------------------------------
# Validate configuration
# ---------------------------------------------------------------------------

log SYNC "Starting Schedules Direct data fetch..."
log SYNC "Fetching ${SD_FETCH_DAYS} day(s) of guide data..."

if [[ ! -f "${CONFIG_FILE}" ]]; then
    log ERROR "Config file not found: ${CONFIG_FILE}"
    exit 1
fi

# ---------------------------------------------------------------------------
# Fetch guide data into a temporary file
# ---------------------------------------------------------------------------

TEMP_FILE="$(mktemp "${OUTPUT_FILE}.tmp.XXXXXX")"

# Validate timeout and retry settings
for variable in SD_FETCH_TIMEOUT SD_FETCH_RETRIES SD_FETCH_KILL_AFTER; do
    if [[ ! "${!variable}" =~ ^[1-9][0-9]{0,8}$ ]]; then
        log ERROR "${variable} must be a positive integer."
        exit 1
    fi
done

if [[ ! "${SD_FETCH_RETRY_DELAY}" =~ ^(0|[1-9][0-9]{0,8})$ ]]; then
    log ERROR "SD_FETCH_RETRY_DELAY must be a non-negative integer."
    exit 1
fi

FETCH_EXIT_CODE=1

for (( attempt=1; attempt<=SD_FETCH_RETRIES; attempt++ )); do
    log SYNC "Fetch attempt ${attempt}/${SD_FETCH_RETRIES}."
    log SYNC "Fetch timeout: ${SD_FETCH_TIMEOUT} seconds."

    # Remove any partial data left by a previous attempt.
    : > "${TEMP_FILE}"

    if timeout --kill-after="${SD_FETCH_KILL_AFTER}s" \
        "${SD_FETCH_TIMEOUT}s" \
        /usr/bin/tv_grab_zz_sdjson \
        --config-file "${CONFIG_FILE}" \
        --output "${TEMP_FILE}" \
        --days "${SD_FETCH_DAYS}"; then

        FETCH_EXIT_CODE=0
        log SYNC "Schedules Direct download completed."
        break
    else
        FETCH_EXIT_CODE=$?

        case "${FETCH_EXIT_CODE}" in
            124)
                log ERROR "Fetch exceeded the configured timeout."
                ;;
            137)
                log ERROR "Fetch was forcibly terminated (SIGKILL)."
                ;;
            *)
                log ERROR "Fetch failed with exit code ${FETCH_EXIT_CODE}."
                ;;
        esac
    fi

    if (( attempt < SD_FETCH_RETRIES )); then
        log WARN "Retrying in ${SD_FETCH_RETRY_DELAY} seconds..."
        sleep "${SD_FETCH_RETRY_DELAY}"
    fi
done

if (( FETCH_EXIT_CODE != 0 )); then
    log ERROR "All ${SD_FETCH_RETRIES} fetch attempts failed."
    log ERROR "Existing XMLTV guide has not been modified."
    exit "${FETCH_EXIT_CODE}"
fi

# ---------------------------------------------------------------------------
# Validate generated XMLTV data
# ---------------------------------------------------------------------------

if [[ ! -s "${TEMP_FILE}" ]]; then
    log ERROR "Generated XMLTV file is empty."
    log ERROR "Existing XMLTV guide has not been modified."
    exit 1
fi

if ! xmllint --nonet --noout "${TEMP_FILE}"; then
    log ERROR "Generated XMLTV file contains invalid XML."
    log ERROR "Existing XMLTV guide has not been modified."
    exit 1
fi

CHANNEL_COUNT="$(xmllint --nonet --xpath \
    'count(/tv/channel)' "${TEMP_FILE}")"

PROGRAMME_COUNT="$(xmllint --nonet --xpath \
    'count(/tv/programme)' "${TEMP_FILE}")"

if [[ "${CHANNEL_COUNT}" == "0" || "${PROGRAMME_COUNT}" == "0" ]]; then
    log ERROR "Generated XMLTV file contains no channels or programmes."
    log ERROR "Existing XMLTV guide has not been modified."
    exit 1
fi

log SYNC "XMLTV validation successful."
log SYNC "Channels: ${CHANNEL_COUNT}"
log SYNC "Programmes: ${PROGRAMME_COUNT}"

# ---------------------------------------------------------------------------
# Publish validated XMLTV guide
# ---------------------------------------------------------------------------

chmod 0644 "${TEMP_FILE}"
mv -f -- "${TEMP_FILE}" "${OUTPUT_FILE}"

TEMP_FILE=""

log SYNC "Completed Schedules Direct data fetch."
log SYNC "XMLTV output: ${OUTPUT_FILE}"
