#!/bin/bash
# File: check-backup-diskspace.sh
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
# Analyzes disk space on backup targets (local Pi staging disk and remote Synology NAS).
# Sends Signal and email notifications if free space drops below 15% (85% used).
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

send_signal() {
    local message="$1"
    local safe_msg
    safe_msg=$(echo "$message" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read().strip()))')
    curl -s -X POST "$SIGNAL_API" -H "Content-Type: application/json" \
         -d "{\"message\": $safe_msg, \"number\": \"$SIGNAL_SENDER\", \"recipients\": [\"$SIGNAL_RECIPIENT\"]}"
}

send_email() {
    local subject="$1"
    local message="$2"
    {
        echo "From: hvh@freedom.nl"
        echo "To: $ADMIN_EMAIL"
        echo "Subject: $subject"
        echo "MIME-Version: 1.0"
        echo "Content-Type: text/plain; charset=UTF-8"
        echo ""
        echo "$message"
    } | msmtp -a default "$ADMIN_EMAIL"
}

# Define Alert Threshold (85% used means 15% free)
ALERT_THRESHOLD=85

# --- 1. Check Local Staging Disk (/mnt/backup_pi_lenovo) ---
if [ -d "/mnt/backup_pi_lenovo" ]; then
    LOCAL_USAGE_PCT=$(df /mnt/backup_pi_lenovo | awk 'NR==2 {print $5}' | sed 's/%//')
    if [[ -n "$LOCAL_USAGE_PCT" && "$LOCAL_USAGE_PCT" -ge "$ALERT_THRESHOLD" ]]; then
        LOCAL_FREE_PCT=$((100 - LOCAL_USAGE_PCT))
        LOCAL_SIZE=$(df -h /mnt/backup_pi_lenovo | awk 'NR==2 {print $4}')
        MSG="🚨 WARNING: Backup server staging disk (/mnt/backup_pi_lenovo) has only ${LOCAL_FREE_PCT}% free space (${LOCAL_SIZE}) remaining! (Used: ${LOCAL_USAGE_PCT}%)"
        send_signal "$MSG"
        send_email "[Pi-Backup] ALERT: Staging Disk Space Low" "$MSG"
    fi
fi

# --- 2. Check Remote NAS (/volume1) ---
# Only check if NAS is reachable to avoid waking it up just for a disk space check.
if ping -c 1 -W 2 "$NAS_IP" &>/dev/null; then
    SSH_OPTS=(-o StrictHostKeyChecking=no -o ConnectTimeout=5)
    NAS_USAGE_PCT=$(sshpass -p "$NAS_PASSWORD" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "df /volume1" 2>/dev/null | awk 'NR==2 {print $5}' | sed 's/%//')
    
    if [[ -n "$NAS_USAGE_PCT" && "$NAS_USAGE_PCT" -ge "$ALERT_THRESHOLD" ]]; then
        NAS_FREE_PCT=$((100 - NAS_USAGE_PCT))
        NAS_SIZE=$(sshpass -p "$NAS_PASSWORD" ssh "${SSH_OPTS[@]}" "$NAS_USER@$NAS_IP" "df -h /volume1" 2>/dev/null | awk 'NR==2 {print $4}')
        MSG="🚨 WARNING: Synology NAS (/volume1) has only ${NAS_FREE_PCT}% free space (${NAS_SIZE}) remaining! (Used: ${NAS_USAGE_PCT}%)"
        send_signal "$MSG"
        send_email "[Pi-Backup] ALERT: NAS Disk Space Low" "$MSG"
    fi
fi

exit 0
