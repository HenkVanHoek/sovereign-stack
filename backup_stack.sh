#!/bin/bash
# File: backup_stack.sh
# Part of the sovereign-stack project.
# Version: See version.py
#
# ==============================================================================
# Sovereign Stack - Backup Script (3-2-1 Strategy)
# ==============================================================================
#
# DESCRIPTION:
# This script creates an encrypted backup of the Sovereign Stack Docker
# environment following the 3-2-1 backup strategy:
#
# 3-2-1 BACKUP STRATEGY:
# - 3 copies of your data (original + 2 backups)
# - 2 different storage media (USB drive + NAS)
# - 1 off-site copy (NAS)
#
# BACKUP LOCATIONS:
# 1. Original data: /home/$USER/docker (Pi)
# 2. Local backup: BACKUP_LOCAL_TARGET/archives (USB drive) - keeps BACKUP_LOCAL_RETENTION_DAYS
# 3. Off-site backup: NAS (latest only)
#
# WHAT IT BACKS UP:
# 1. Remote Synapse VM (via Tailscale VPN):
#    - Database dump from synapse_db container
#    - Synapse data via rsync
#
# 2. Local MariaDB databases (skipped if migrated to dedicated Proxmox VMs):
#    - Nextcloud database (if nextcloud-db container is still running locally)
#    - Any other MariaDB databases in the stack
#
# 3. Docker volumes and configuration:
#    - All Docker data directories (excluding large media files)
#    - Configuration files from /home/$USER/docker
#
# EXCLUDED (to save space and time):
#    - Frigate recordings/clips (stored on NAS)
#    - AdGuard query logs
#    - Cache directories
#    - Log files
#    - Backup archives
#
# OUTPUT:
#    - Local: BACKUP_LOCAL_TARGET/archives (USB drive) - keeps BACKUP_LOCAL_RETENTION_DAYS
#    - Remote: NAS (latest only) - see .env for off-site settings
#    - Filename: sovereign_stack_YYYYMMDD_HHMMSS.tar.gz.enc
#
# DEPENDENCIES:
#    - bc (for temperature checks)
#    - openssl (for encryption)
#    - tar, rsync, ssh, sshpass
#    - Docker daemon
#
# CONFIGURATION:
#    See .env for:
#    - BACKUP_LOCAL_TARGET: Where local backups are stored (USB drive)
#    - BACKUP_ENCRYPTION_KEY: Encryption password
#    - Remote Synapse VM settings
#    - Off-site Backup settings (BACKUP_OFFSITE_*)
#    - Signal notifications
#
# USAGE:
#    ./backup_stack.sh
#
# SCHEDULED:
#    Via cron: 0 1 * * * /home/$USER/docker/backup_stack.sh >> /home/$USER/docker/backups/cron.log 2>&1
#
# ==============================================================================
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
# along with this program.  See [https://www.gnu.org/licenses](https://www.gnu.org/licenses).
# ==============================================================================

# shellcheck disable=SC2154
set -u
# Set USER if not defined (needed for cron)
if [ -z "${USER:-}" ]; then
    USER=$(whoami)
fi

# --- 1. Environment & Path Setup ---
ERR_FOUND=0
FAILED_STAGES=""
START_TIME=$(date +%s)
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)
ENV_FILE="${SCRIPT_DIR}/.env"

if [[ -f "$ENV_FILE" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
else
    echo "Error: Configuration file not found at $ENV_FILE"
    exit 1
fi

# Load Version from version.py
VERSION_FILE="${SCRIPT_DIR}/version.py"
APP_VERSION=$(grep "__version__" "$VERSION_FILE" | sed -E 's/.*["'\''^]([^"'\''^]+)["'\''^].*/\1/')

# --- 2. Identity & Lock Guard ---
SCRIPT_NAME=$(basename "$0")

if [[ $EUID -eq 0 ]]; then
    echo "[$SCRIPT_NAME][ERROR] This script should NOT be run with sudo directly."
    exit 1
fi

exec 100>/tmp/sovereign_backup.lock
if ! flock -n 100; then
    exit 0
fi

# --- 3. Functions ---
send_signal() {
    local message="$1"
    # We escapen de regeleinden zodat JSON ze begrijpt
    local json_msg=$(echo "$message" | sed ':a;N;$!ba;s/\n/\\n/g')

    curl -s -u "admin:${SIGNAL_PASS}" -X POST "${SIGNAL_URL}" \
         -H "Content-Type: application/json" \
         -d "{\"message\": \"$json_msg\", \"number\": \"$SIGNAL_SENDER\", \"recipients\": [\"$SIGNAL_RECIPIENT\"]}" > /dev/null 2>&1
}

log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - [$SCRIPT_NAME] - $1" | tee -a "$LOGFILE"
}

log_stream() {
    while IFS= read -r line; do
        echo "$(date '+%Y-%m-%d %H:%M:%S') - $line" >> "$LOGFILE"
    done
}

# --- 4. Thermal & System Health ---
get_temp() {
    if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
        awk '{print $1/1000}' /sys/class/thermal/thermal_zone0/temp
    else
        echo "0"
    fi
}

CURRENT_TEMP=$(get_temp)
DISK_USAGE=$(df -h "$BACKUP_LOCAL_TARGET" | awk 'NR==2 {print $5}')

# --- 5. Start Session & Safety Check ---
{
    echo "========================================================================"
    echo "=== Sovereign Backup Routine v$APP_VERSION Started ==="
    echo "Date: $(date)"
    echo "Temperature: ${CURRENT_TEMP}°C | Disk Usage Target: $DISK_USAGE"
    echo "========================================================================"
} >> "$LOGFILE"

if (( $(echo "$CURRENT_TEMP >= 80" | bc -l) )); then
    MSG="❌ ABORTED: CPU Temperature too high (${CURRENT_TEMP}°C). Safety shutdown."
    log_message "$MSG"
    send_signal "$MSG"
    exit 1
fi

if [[ ! -d "$BACKUP_LOCAL_TARGET" ]]; then
    MSG="❌ CRITICAL: Target $BACKUP_LOCAL_TARGET not found. Drive not mounted?"
    log_message "$MSG"
    send_signal "$MSG"
    exit 1
fi

send_signal "🚀 PiBackup v$APP_VERSION: Started. Temp: ${CURRENT_TEMP}°C, Disk: $DISK_USAGE"

# --- 6. Pre-Flight Retention & Cleanup ---
log_message "Running pre-flight retention cleanup..."
ARCHIVE_DIR="${BACKUP_LOCAL_TARGET}/archives"
mkdir -p "$ARCHIVE_DIR"

find "$ARCHIVE_DIR" -name "sovereign_stack_*.enc" -mtime +"${BACKUP_LOCAL_RETENTION_DAYS}" -delete

DISK_USAGE=$(df -h "$BACKUP_LOCAL_TARGET" | awk 'NR==2 {print $5}')
log_message "Disk Usage Target after cleanup: $DISK_USAGE"

# --- 7. Remote Synapse Fleet (Skipped) ---
# Note: Matrix VM Fleet backups are now handled exclusively by vloot-visser.sh on the pi_backup server
# to avoid duplicate backup pulls and resource lock contention.

# --- 8. Local Database Exports ---
# Note: Nextcloud is fully migrated to dedicated Proxmox VM.
# If nextcloud-db is still running locally, export it; otherwise skip cleanly.
if docker ps --format '{{.Names}}' | grep -qw "nextcloud-db"; then
    log_message "Exporting local Nextcloud MariaDB..."
    if ! sudo docker exec nextcloud-db mariadb-dump -u root -p"$NEXTCLOUD_DB_ROOT_PASSWORD" --all-databases | sudo tee "${SCRIPT_DIR}/all_databases.sql" > /dev/null 2> >(log_stream); then
        log_message "WARNING: Local database export failed."
        ERR_FOUND=1
        FAILED_STAGES+="[LocalDB] "
    fi
else
    log_message "Local Nextcloud MariaDB skipped (migrated to dedicated VM)."
fi

# --- 9. Local Archive & Encryption ---
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
FILENAME="sovereign_stack_${TIMESTAMP}.tar.gz.enc"
TEMP_ARCHIVE="/tmp/sovereign_stack_${TIMESTAMP}.tar.gz"

log_message "Creating archive (excluding media)..."
EXCLUDES=("--exclude=adguardhome/work/data/querylog.json*" "--exclude=storage/recordings/*" "--exclude=storage/clips/*" "--exclude=storage/exports/*" "--exclude=**/cache/**" "--exclude=**/*.sock" "--exclude=*.log" "--exclude=backups")

log_message "Available space on /tmp: $(df -h /tmp | awk 'NR==2 {print $4}')"
log_message "Available space on target: $(df -h "$BACKUP_LOCAL_TARGET" | awk 'NR==2 {print $4}')"

set +e
sudo tar "${EXCLUDES[@]}" -czf "$TEMP_ARCHIVE" -C "$SCRIPT_DIR" . 2>&1 | tee -a "$LOGFILE"
TAR_RET=$?
set -u

if [ $TAR_RET -eq 1 ]; then
    log_message "WARNING: Tar reported files changed during read (Code 1). Continuing."
elif [ $TAR_RET -gt 1 ]; then
    log_message "ERROR: Tar failed with fatal error $TAR_RET."
    ERR_FOUND=1
    FAILED_STAGES+="[Archive:TAR_FATAL] "
fi

log_message "Encrypting archive to 8TB drive..."
if ! openssl enc -aes-256-cbc -salt -pbkdf2 -in "$TEMP_ARCHIVE" -out "${ARCHIVE_DIR}/${FILENAME}" -k "$BACKUP_ENCRYPTION_KEY"; then
    log_message "ERROR: Encryption failed."
    ERR_FOUND=1
    FAILED_STAGES+="[Encryption] "
fi

# --- 10. Off-site Backup (3-2-1 Strategy) ---
log_message "Syncing backup to off-site target ($BACKUP_OFFSITE_IP/$BACKUP_OFFSITE_PATH) (3-2-1 strategy)..."

if ! command -v sshpass &> /dev/null; then
    log_message "Installing sshpass..."
    sudo apt update && sudo apt install -y sshpass
fi

if [ "${BACKUP_OFFSITE_WOL:-YES}" = "YES" ]; then
    log_message "Waking up off-site target via WoL..."
    "${SCRIPT_DIR}/wake_target.sh" "${BACKUP_OFFSITE_MAC}" "${BACKUP_OFFSITE_IP}" \
        "${BACKUP_OFFSITE_MAX_RETRIES:-15}" "${BACKUP_OFFSITE_RETRY_WAIT:-6}"
    log_message "Off-site target is awake."
fi

if sshpass -p "$BACKUP_OFFSITE_PASSWORD" ssh -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new \
    "$BACKUP_OFFSITE_USER@$BACKUP_OFFSITE_IP" "mkdir -p $BACKUP_OFFSITE_PATH"; then
    log_message "Copying backup to off-site target $BACKUP_OFFSITE_IP/$BACKUP_OFFSITE_PATH ..."
    if sshpass -p "$BACKUP_OFFSITE_PASSWORD" ssh -o StrictHostKeyChecking=accept-new \
        "$BACKUP_OFFSITE_USER@$BACKUP_OFFSITE_IP" \
        "dd of=\"$BACKUP_OFFSITE_PATH/${FILENAME}\" status=none" < "${ARCHIVE_DIR}/${FILENAME}"; then
        log_message "✅ Backup synced to off-site target successfully."

        sshpass -p "$BACKUP_OFFSITE_PASSWORD" ssh -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new \
            "$BACKUP_OFFSITE_USER@$BACKUP_OFFSITE_IP" "cd $BACKUP_OFFSITE_PATH && ls -t sovereign_stack_*.enc | tail -n +$((BACKUP_OFFSITE_RETENTION_VERSIONS + 1)) | xargs -r rm"
    else
        log_message "WARNING: Failed to sync backup to off-site target."
        ERR_FOUND=1
        FAILED_STAGES+="[NAS_Transfer] "
    fi
else
    log_message "WARNING: Failed to create NAS backup directory."
    ERR_FOUND=1
    FAILED_STAGES+="[NAS_Connect] "
fi

sudo rm -f "$TEMP_ARCHIVE"
sudo rm -f "${SCRIPT_DIR}/all_databases.sql"

# --- 11. Final Report ---
END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))
FINAL_TEMP=$(get_temp)

if [ $ERR_FOUND -eq 0 ]; then
    STATUS="✅ SUCCESS"
else
    STATUS="⚠️ ERRORS: ${FAILED_STAGES}"
fi

MSG="PiBackup v$APP_VERSION: $STATUS
Duration: $((DURATION / 60))m $((DURATION % 60))s
Temp: ${FINAL_TEMP}°C
Archive: $FILENAME"

log_message "--- $MSG ---"
send_signal "$MSG"

# --- 12. Email Report (msmtp Forwarder) ---
log_message "Sending log report via msmtp forwarder..."

# Search for errors only from the start of this specific backup run
START_MARKER="=== Sovereign Backup Routine v"
START_LINE=$(grep -n "$START_MARKER" "$LOGFILE" | tail -n 1 | cut -d: -f1)
if [ -n "$START_LINE" ]; then
    ERR_SUMMARY=$(tail -n +"$START_LINE" "$LOGFILE" | grep -iE "error|warning|fatal" | tail -n 10)
else
    ERR_SUMMARY=$(grep -iE "error|warning|fatal" "$LOGFILE" | tail -n 10)
fi

{
    echo "To: hvh@freedom.nl"
    echo "From: hvh@freedom.nl"
    echo "Subject: PiBackup $STATUS: $FILENAME"
    echo "Content-Type: text/plain; charset=UTF-8"
    echo ""
    echo "Backup Report v$APP_VERSION"
    echo "--------------------------"
    echo -e "$MSG"
    echo ""
    echo "Quick Issue Diagnosis (Last Issues):"
    echo "------------------------------------"
    if [ -z "$ERR_SUMMARY" ]; then echo "None detected."; else echo "$ERR_SUMMARY"; fi
    echo ""
    echo "Detailed Log Extract (last 25 lines):"
    echo "------------------------------------"
    tail -n 25 "$LOGFILE"
} | /usr/bin/msmtp -t

exit "$ERR_FOUND"
