#!/bin/bash
# File: update_signal_api.sh
# Part of the sovereign-stack project.
# Version: See version.py

# Copyright (C) 2026 Henk van Hoek
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see https://www.gnu.org/licenses.

# ==============================================================================
# Sovereign Stack - Signal CLI REST API Auto-Updater & Health Guard
# ==============================================================================
#
# DESCRIPTION:
# Automatically checks for new Docker image releases of bbernhard/signal-cli-rest-api,
# updates the container if a new version is available, verifies the Signal account
# registration status, and sends an email notification with the result (success/failure).
#
# WHAT IT DOES:
# 1. Enforces running as standard user (hvhoek), not root.
# 2. Acquires process lock to prevent overlapping runs.
# 3. Pulls latest image and detects if an update is available.
# 4. Restarts/recreates the signal-api container if updated (or --force).
# 5. Verifies API health and account registration status (+31651107603).
# 6. Sends a formatted email report via msmtp (Freedom.nl SMTP).
#
# USAGE:
# ./update_signal_api.sh           # Normal check & update (emails on update, failure, or weekly)
# ./update_signal_api.sh --force   # Force container restart & send test email report
#
# EXIT CODES:
# 0 = Success (updated or already up to date)
# 1 = Error during update or account unregistered
# ==============================================================================

set -euo pipefail

# --- 1. Identity Guard ---
if [[ $EUID -eq 0 ]]; then
    echo "[ERROR] This script should NOT be run with sudo or as root." >&2
    exit 1
fi

if [ -z "${USER:-}" ]; then
    USER=$(whoami)
fi

# --- 2. Process Lock Guard ---
exec 350>/tmp/sovereign_signal_update.lock
if ! flock -n 350; then
    echo "[INFO] Signal API update script is already running."
    exit 0
fi

# --- 3. Environment & Configuration ---
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)
ENV_PATH="${SCRIPT_DIR}/.env"
LOG_DIR="${SCRIPT_DIR}/logs"
LOG_FILE="${LOG_DIR}/signal_update.log"
mkdir -p "$LOG_DIR"

if [ -f "$ENV_PATH" ]; then
    set -a
    # shellcheck source=/dev/null
    source <(sed 's/\r$//' "$ENV_PATH")
    set +a
fi

ADMIN_EMAIL="${ADMIN_EMAIL:-hvh@freedom.nl}"
CONTAINER_NAME="signal-api"
IMAGE_NAME="bbernhard/signal-cli-rest-api:latest"
RAW_SIGNAL_PORT="${PORT_SIGNAL_API:-127.0.0.1:8099}"
if [[ "$RAW_SIGNAL_PORT" == *:* ]]; then
    SIGNAL_API_URL="http://${RAW_SIGNAL_PORT}"
else
    SIGNAL_API_URL="http://127.0.0.1:${RAW_SIGNAL_PORT}"
fi
TARGET_ACCOUNT="${SIGNAL_SENDER:-+31651107603}"
FORCE_UPDATE=0

if [[ "${1:-}" == "--force" ]]; then
    FORCE_UPDATE=1
fi

START_TIME=$(date '+%Y-%m-%d %H:%M:%S')
ERR_FOUND=0
UPDATE_PERFORMED=0
DETAIL_LOG=""

log_msg() {
    local msg="$(date '+%Y-%m-%d %H:%M:%S') - $1"
    echo "$msg" | tee -a "$LOG_FILE"
    DETAIL_LOG+="${msg}\n"
}

log_msg "=== Start Signal API Update & Health Check ==="

# --- 4. Inspect Current Container Image ---
OLD_IMAGE_ID=$(docker inspect --format='{{.Image}}' "${CONTAINER_NAME}" 2>/dev/null || echo "none")
log_msg "Current Container Image ID: ${OLD_IMAGE_ID}"

# --- 5. Pull Latest Image ---
log_msg "Checking for latest Docker image (${IMAGE_NAME})..."
PULL_OUTPUT=$(docker pull "${IMAGE_NAME}" 2>&1) || {
    log_msg "ERROR: Docker pull failed: ${PULL_OUTPUT}"
    ERR_FOUND=1
}

NEW_IMAGE_ID=$(docker inspect --format='{{.Id}}' "${IMAGE_NAME}" 2>/dev/null || echo "none")
log_msg "Latest available Image ID: ${NEW_IMAGE_ID}"

# --- 6. Perform Container Update if Changed or Forced ---
if [ "$OLD_IMAGE_ID" != "$NEW_IMAGE_ID" ] || [ $FORCE_UPDATE -eq 1 ]; then
    if [ "$OLD_IMAGE_ID" != "$NEW_IMAGE_ID" ]; then
        log_msg "🚀 New Signal API image detected. Rebuilding container..."
    else
        log_msg "ℹ️ Forcing restart/update (--force passed)..."
    fi

    cd "$SCRIPT_DIR"
    if docker compose up -d --no-deps "${CONTAINER_NAME}" 2>&1 | tee -a "$LOG_FILE"; then
        log_msg "✅ Container ${CONTAINER_NAME} successfully restarted with the latest image."
        UPDATE_PERFORMED=1
    else
        log_msg "❌ ERROR: Docker compose restart failed."
        ERR_FOUND=1
    fi
else
    log_msg "ℹ️ Image is already up-to-date. No container restart needed."
fi

# --- 7. Wait & Verify API Health ---
log_msg "Checking Signal API service health..."
MAX_WAIT=30
WAITED=0
API_READY=0

while [ $WAITED -lt $MAX_WAIT ]; do
    if curl -s -f "${SIGNAL_API_URL}/v1/about" > /dev/null 2>&1; then
        API_READY=1
        break
    fi
    sleep 2
    WAITED=$((WAITED + 2))
done

if [ $API_READY -eq 1 ]; then
    ABOUT_INFO=$(curl -s "${SIGNAL_API_URL}/v1/about")
    log_msg "✅ Signal API endpoint is online: ${ABOUT_INFO}"
else
    log_msg "❌ ERROR: Signal API did not respond within ${MAX_WAIT} seconds."
    ERR_FOUND=1
fi

# --- 8. Check Account Registration Status ---
log_msg "Checking registered accounts via API..."
ACCOUNTS_JSON=$(curl -s "${SIGNAL_API_URL}/v1/accounts" 2>/dev/null || echo "[]")

if echo "$ACCOUNTS_JSON" | grep -q "${TARGET_ACCOUNT}"; then
    log_msg "✅ Account ${TARGET_ACCOUNT} is successfully registered and active."
    ACCOUNT_STATUS="Linked and active (${TARGET_ACCOUNT})"
else
    log_msg "⚠️ ALARM: Account ${TARGET_ACCOUNT} is NOT linked or registered!"
    log_msg "Scan the QR code to re-link: ${SIGNAL_API_URL}/v1/qrcodelink?device_name=sysops-mail"
    ACCOUNT_STATUS="⚠️ NOT LINKED / EXPIRED! QR code scan required."
    ERR_FOUND=1
fi

# --- 9. Determine Status & Subject ---
if [ $ERR_FOUND -eq 0 ]; then
    if [ $UPDATE_PERFORMED -eq 1 ]; then
        EMAIL_SUBJECT="✅ Signal API Update: Successfully updated and operational"
        STATUS_SUMMARY="The Signal API container has been successfully updated to the latest version and all functions are operational."
    else
        EMAIL_SUBJECT="✅ Signal API Check: Up-to-date and operational"
        STATUS_SUMMARY="The Signal API container was checked. The image was already up-to-date and the Signal account is active."
    fi
else
    EMAIL_SUBJECT="🚨 Signal API Alert: Update failed or account unlinked"
    STATUS_SUMMARY="A problem was detected with the Signal API service or the account link."
fi

# --- 10. Send Email Report via msmtp ---
log_msg "Sending email report to ${ADMIN_EMAIL}..."

if command -v msmtp &> /dev/null; then
    {
        echo "To: ${ADMIN_EMAIL}"
        echo "From: ${ADMIN_EMAIL}"
        echo "Subject: ${EMAIL_SUBJECT}"
        echo "Content-Type: text/plain; charset=UTF-8"
        echo ""
        echo "Sovereign Stack - Signal API Status Report"
        echo "=========================================="
        echo "Date / Time          : $(date '+%Y-%m-%d %H:%M:%S')"
        echo "Host                 : $(hostname) (Mail Server)"
        echo "Result               : ${STATUS_SUMMARY}"
        echo "Update Performed     : $([ $UPDATE_PERFORMED -eq 1 ] && echo 'Yes (new image)' || echo 'No (already up-to-date)')"
        echo "Account Status       : ${ACCOUNT_STATUS}"
        echo ""
        if [ "$ACCOUNT_STATUS" != "Linked and active (${TARGET_ACCOUNT})" ]; then
            echo "ACTION REQUIRED:"
            echo "----------------"
            echo "Re-link your Signal app by opening this URL:"
            echo "${SIGNAL_API_URL}/v1/qrcodelink?device_name=sysops-mail"
            echo ""
        fi
        echo "Detailed Log:"
        echo "-------------"
        echo -e "${DETAIL_LOG}"
        echo ""
        echo "Last lines from log file (${LOG_FILE}):"
        tail -n 20 "$LOG_FILE"
    } | msmtp -t
    log_msg "✅ Email report successfully sent via msmtp."
else
    log_msg "⚠️ msmtp not found, unable to send email."
fi

log_msg "=== Signal API Update & Health Check Finished with exit code ${ERR_FOUND} ==="

exit "$ERR_FOUND"
