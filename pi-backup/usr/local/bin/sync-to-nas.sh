#!/bin/bash
# File: sync-to-nas.sh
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
# DESCRIPTION:
# Consolidates and synchronizes backups from the pi_backup 2TB HDD (including Proxmox vzdump
# image backups and Matrix Fleet backups) to the Synology NAS (NASBU1).
# Sends WoL magic packet to wake the NAS and polls until online before rsyncing.
# ==============================================================================

# 1. Load Environment Config
ENV_FILE="/usr/local/etc/vloot-visser.env"
if [[ -f "$ENV_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$ENV_FILE"
else
    echo "Error: Configuration file not found at $ENV_FILE"
    exit 1
fi

START_TIME=$(date +%s)
TIMESTAMP=$(date +%Y%m%d_%H%M)
SESSION_LOG="/tmp/nas_sync_session_$TIMESTAMP.log"

# --- Functions ---
get_temp() {
    if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
        awk '{print $1/1000}' /sys/class/thermal/thermal_zone0/temp
    else
        echo "0"
    fi
}

send_signal() {
    local message="$1"
    local safe_msg
    safe_msg=$(echo "$message" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read().strip()))')
    curl -s -X POST "$SIGNAL_API" -H "Content-Type: application/json" \
         -d "{\"message\": $safe_msg, \"number\": \"$SIGNAL_SENDER\", \"recipients\": [\"$SIGNAL_RECIPIENT\"]}"
}

# --- Start Routine ---
START_TEMP=$(get_temp)
{
    echo "===================================================="
    echo "NAS Sync Report: $TIMESTAMP"
    echo "Start temperature: ${START_TEMP}°C"
    echo "===================================================="
} > "$SESSION_LOG"

# 2. Wake-on-LAN to wake Synology NAS
if [ "$NAS_WOL" = "YES" ]; then
    echo "[$(date +%H:%M:%S)] Sending WoL packet to NAS ($NAS_MAC)..." >> "$SESSION_LOG"
    if ! command -v wakeonlan &> /dev/null; then
        echo "Error: wakeonlan is not installed. Installing..." >> "$SESSION_LOG"
        sudo apt update && sudo apt install -y wakeonlan >> "$SESSION_LOG" 2>&1
    fi
    wakeonlan "$NAS_MAC" >> "$SESSION_LOG" 2>&1
    
    echo "[$(date +%H:%M:%S)] Polling NAS IP ($NAS_IP) until online..." >> "$SESSION_LOG"
    RETRY_COUNT=0
    MAX_RETRIES=15
    RETRY_WAIT=8
    NAS_ONLINE=false
    
    while [ "$RETRY_COUNT" -lt "$MAX_RETRIES" ]; do
        if ping -c 1 -W 1 "$NAS_IP" &> /dev/null; then
            echo "[$(date +%H:%M:%S)] NAS responded to ping. Buffer wait for SSH..." >> "$SESSION_LOG"
            sleep 8
            NAS_ONLINE=true
            break
        fi
        RETRY_COUNT=$((RETRY_COUNT + 1))
        sleep "$RETRY_WAIT"
    done
    
    if [ "$NAS_ONLINE" = false ]; then
        MSG="❌ NAS Sync FAILED: NAS ($NAS_IP) did not wake up in time."
        echo "$MSG" >> "$SESSION_LOG"
        send_signal "$MSG"
        msmtp -a default "$ADMIN_EMAIL" < "$SESSION_LOG"
        exit 1
    fi
fi

# 3. Perform Sync via Rsync
if ! command -v sshpass &> /dev/null; then
    echo "Installing sshpass..." >> "$SESSION_LOG"
    sudo apt update && sudo apt install -y sshpass >> "$SESSION_LOG" 2>&1
fi

SSH_OPTS=(-o StrictHostKeyChecking=no -o ConnectTimeout=10)
export SSHPASS="$NAS_PASSWORD"

echo "[$(date +%H:%M:%S)] Creating NAS destination directory ($NAS_PATH)..." >> "$SESSION_LOG"
if ! sshpass -e ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "mkdir -p $NAS_PATH"; then
    MSG="❌ NAS Sync FAILED: Could not connect to NAS via SSH."
    echo "$MSG" >> "$SESSION_LOG"
    send_signal "$MSG"
    msmtp -a default "$ADMIN_EMAIL" < "$SESSION_LOG"
    exit 1
fi

# Create a secure temporary password file for sshpass
PASS_FILE="/tmp/nas_sync_pass_$TIMESTAMP.tmp"
echo -n "$NAS_PASSWORD" > "$PASS_FILE"
chmod 600 "$PASS_FILE"

SYNC_ERRORS=0

# Sync Proxmox Backups
if [ -d "/mnt/backup_pi_lenovo/proxmox_backups" ]; then
    echo "[$(date +%H:%M:%S)] Syncing Proxmox VM/LXC Backups..." >> "$SESSION_LOG"
    if ! tar -C /mnt/backup_pi_lenovo -cf - proxmox_backups | sshpass -f "$PASS_FILE" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "tar -C $NAS_PATH -xf -" >> "$SESSION_LOG" 2>&1; then
        ((SYNC_ERRORS++))
        echo "ERROR: Failed to sync Proxmox backups." >> "$SESSION_LOG"
    fi
fi

# Sync Remote Synapse Configs & DB dumps
if [ -d "/mnt/backup_pi_lenovo/remote_synapse" ]; then
    echo "[$(date +%H:%M:%S)] Syncing Remote Synapse Backups..." >> "$SESSION_LOG"
    if ! tar -C /mnt/backup_pi_lenovo -cf - remote_synapse | sshpass -f "$PASS_FILE" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "tar -C $NAS_PATH -xf -" >> "$SESSION_LOG" 2>&1; then
        ((SYNC_ERRORS++))
        echo "ERROR: Failed to sync Synapse configs." >> "$SESSION_LOG"
    fi
fi

# Sync Central Databases
if [ -d "/mnt/backup_pi_lenovo/database" ]; then
    echo "[$(date +%H:%M:%S)] Syncing Database Dumps..." >> "$SESSION_LOG"
    if ! tar -C /mnt/backup_pi_lenovo -cf - database | sshpass -f "$PASS_FILE" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "tar -C $NAS_PATH -xf -" >> "$SESSION_LOG" 2>&1; then
        ((SYNC_ERRORS++))
        echo "ERROR: Failed to sync databases." >> "$SESSION_LOG"
    fi
fi

# Sync Lenovo VM files if any
if [ -d "/mnt/backup_pi_lenovo/lenovo_vms" ]; then
    echo "[$(date +%H:%M:%S)] Syncing Lenovo Legacy VMs..." >> "$SESSION_LOG"
    if ! tar -C /mnt/backup_pi_lenovo -cf - lenovo_vms | sshpass -f "$PASS_FILE" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "tar -C $NAS_PATH -xf -" >> "$SESSION_LOG" 2>&1; then
        ((SYNC_ERRORS++))
        echo "ERROR: Failed to sync Lenovo VMs." >> "$SESSION_LOG"
    fi
fi

# 4. Clean up old backups on NAS (optional)
echo "[$(date +%H:%M:%S)] Cleaning up old files on NAS (older than $NAS_RETENTION_DAYS days)..." >> "$SESSION_LOG"
# Clean Proxmox backups older than NAS_RETENTION_DAYS days
sshpass -f "$PASS_FILE" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "find $NAS_PATH -type f -mtime +$NAS_RETENTION_DAYS -name '*.zst' -o -name '*.sql' -delete" >> "$SESSION_LOG" 2>&1

# Remove password file
rm -f "$PASS_FILE"

# 5. Wrap-up
END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))
FINAL_TEMP=$(get_temp)

if [ "$SYNC_ERRORS" -eq 0 ]; then
    STATUS="✅ SUCCESSFUL"
else
    STATUS="⚠️ WARNING ($SYNC_ERRORS sync errors)"
fi

REPORT="📦 NAS Sync: $TIMESTAMP
Status: $STATUS
Temp: ${START_TEMP}°C -> ${FINAL_TEMP}°C
Duration: ${DURATION}s"

echo -e "\nSummary:\n$REPORT" >> "$SESSION_LOG"
send_signal "$REPORT"

# Send Email Report
{
    echo "From: hvh@freedom.nl"
    echo "To: $ADMIN_EMAIL"
    echo "Subject: [Pi-Backup] NAS Sync Report - $STATUS"
    echo "MIME-Version: 1.0"
    echo "Content-Type: text/plain; charset=UTF-8"
    echo ""
    cat "$SESSION_LOG"
} | msmtp -a default "$ADMIN_EMAIL"

# Append to main log and clean up session log
cat "$SESSION_LOG" >> "$LOG_FILE"
rm -f "$SESSION_LOG"

exit "$SYNC_ERRORS"
