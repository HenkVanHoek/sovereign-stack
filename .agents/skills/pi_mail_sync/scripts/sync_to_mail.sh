#!/bin/bash
# File: sync_to_mail.sh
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
# Sovereign Stack - Safe Synchronization to Mail Pi Host
# ==============================================================================
# DESCRIPTION:
# Safely inspects drift and synchronizes allowlisted sovereign-stack scripts and
# configurations from the local Git workspace to /home/hvhoek/docker on the mail
# Raspberry Pi host (192.168.178.118, with Tailscale fallback 100.73.81.103).
# Defaults to dry-run mode; requires --apply to write remote changes.
# ==============================================================================

set -euo pipefail

# --- Identity Guard ---
if [[ $EUID -eq 0 ]]; then
    echo "[ERROR] Do not run this script as root or with sudo." >&2
    exit 1
fi

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/../../../.." &> /dev/null && pwd)

MAIL_LAN_IP="${MAIL_LAN_IP:-192.168.178.118}"
MAIL_TAILSCALE_IP="${MAIL_TAILSCALE_IP:-100.73.81.103}"
MAIL_USER="${MAIL_USER:-hvhoek}"
REMOTE_DIR="${REMOTE_DIR:-/home/hvhoek/docker}"

APPLY=0
WITH_COMPOSE=0
RUN_UP=0

for arg in "$@"; do
    case "$arg" in
        --apply)
            APPLY=1
            ;;
        --with-compose)
            WITH_COMPOSE=1
            ;;
        --up)
            RUN_UP=1
            ;;
        -h|--help)
            echo "Usage: $0 [--apply] [--with-compose] [--up]"
            echo "  (default)       Dry-run: inspect connectivity and file drift only"
            echo "  --apply         Back up remote targets and sync allowlisted scripts/files"
            echo "  --with-compose  Include docker-compose.yaml in the diff/sync"
            echo "  --up            Run 'docker compose up -d --remove-orphans' after --apply"
            exit 0
            ;;
        *)
            echo "[ERROR] Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

if [[ $RUN_UP -eq 1 && $APPLY -eq 0 ]]; then
    echo "[ERROR] --up requires --apply." >&2
    exit 1
fi

SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new)

# Resolve reachable host (LAN preferred, Tailscale fallback)
TARGET_HOST=""
if ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${MAIL_LAN_IP}" "true" 2>/dev/null; then
    TARGET_HOST="$MAIL_LAN_IP"
elif ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${MAIL_TAILSCALE_IP}" "true" 2>/dev/null; then
    TARGET_HOST="$MAIL_TAILSCALE_IP"
else
    echo "[ERROR] Unable to reach mail host via LAN (${MAIL_LAN_IP}) or Tailscale (${MAIL_TAILSCALE_IP})." >&2
    exit 1
fi

echo "[INFO] Connected to ${MAIL_USER}@${TARGET_HOST}:${REMOTE_DIR}"

# Explicit allowlist of safe, non-secret operational files
SYNC_FILES=(
    "alloy-config/config.alloy"
    "backup_stack.sh"
    "check_docker_socket.sh"
    "check_env_consistency.sh"
    "clean_stack.sh"
    "fail2ban/data/jail.local"
    "monitor_backup.sh"
    "required_vars.yaml"
    "restore_stack.sh"
    "run_task.sh"
    "update_nextcloud_apps.sh"
    "update_signal_api.sh"
    "verify_env.sh"
    "version.py"
    "vloot-visser.sh"
    "wake_target.sh"
)

if [[ $WITH_COMPOSE -eq 1 ]]; then
    SYNC_FILES+=("docker-compose.yaml")
fi

# Verify local files exist before proceeding
cd "$REPO_ROOT"
for rel in "${SYNC_FILES[@]}"; do
    if [[ ! -f "$rel" ]]; then
        echo "[ERROR] Missing local file: $rel" >&2
        exit 1
    fi
done

# Inspect drift for each allowlisted file
echo ""
echo "=== Drift Inspection (remote vs local) ==="
CHANGED_FILES=()
for rel in "${SYNC_FILES[@]}"; do
    if ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "test -f '${REMOTE_DIR}/${rel}'"; then
        if diff_out=$(ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "cat '${REMOTE_DIR}/${rel}'" | diff -u --label "remote:${rel}" --label "local:${rel}" - "$rel" || true); then
            if [[ -n "$diff_out" ]]; then
                echo "[DIFF] ${rel} differs from remote"
                CHANGED_FILES+=("$rel")
            else
                echo "[OK]   ${rel} is in sync"
            fi
        fi
    else
        echo "[NEW]  ${rel} does not exist on remote yet"
        CHANGED_FILES+=("$rel")
    fi
done

if [[ $WITH_COMPOSE -eq 0 ]]; then
    echo ""
    echo "[INFO] docker-compose.yaml is excluded by default (pass --with-compose to inspect/sync it)."
fi

if [[ ${#CHANGED_FILES[@]} -eq 0 ]]; then
    echo ""
    echo "[OK] All selected files are already synchronized."
    exit 0
fi

if [[ $APPLY -eq 0 ]]; then
    echo ""
    echo "[DRY-RUN] ${#CHANGED_FILES[@]} file(s) would be updated: ${CHANGED_FILES[*]}"
    echo "[DRY-RUN] Re-run with --apply to create a remote backup and sync these files."
    exit 0
fi

# Create timestamped backup on remote before overwriting
BACKUP_STAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_SUBDIR="${REMOTE_DIR}/backups/sync_${BACKUP_STAMP}"
echo ""
echo "[INFO] Creating remote backup at ${BACKUP_SUBDIR}..."
ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "mkdir -p '${BACKUP_SUBDIR}'"

for rel in "${CHANGED_FILES[@]}"; do
    ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "if [ -f '${REMOTE_DIR}/${rel}' ]; then mkdir -p \"\$(dirname '${BACKUP_SUBDIR}/${rel}')\" && cp -p '${REMOTE_DIR}/${rel}' '${BACKUP_SUBDIR}/${rel}'; fi"
done

# Copy changed files safely
echo "[INFO] Syncing ${#CHANGED_FILES[@]} file(s)..."
for rel in "${CHANGED_FILES[@]}"; do
    ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "mkdir -p \"\$(dirname '${REMOTE_DIR}/${rel}')\""
    scp -q "${SSH_OPTS[@]}" "$rel" "${MAIL_USER}@${TARGET_HOST}:${REMOTE_DIR}/${rel}"
    if [[ "$rel" == *.sh ]]; then
        ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "chmod +x '${REMOTE_DIR}/${rel}'"
    fi
    echo "  -> Synced ${rel}"
done

# Validate Docker Compose configuration remotely
echo "[INFO] Validating remote Docker Compose configuration..."
ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "cd '${REMOTE_DIR}' && docker compose config --quiet"
echo "[OK] Remote Docker Compose configuration is valid."

if [[ $RUN_UP -eq 1 ]]; then
    echo "[INFO] Applying container updates via docker compose up -d --remove-orphans..."
    ssh "${SSH_OPTS[@]}" "${MAIL_USER}@${TARGET_HOST}" "cd '${REMOTE_DIR}' && docker compose up -d --remove-orphans"
    echo "[OK] Container stack updated."
fi

echo ""
echo "[SUCCESS] Synchronization to ${TARGET_HOST} completed."
