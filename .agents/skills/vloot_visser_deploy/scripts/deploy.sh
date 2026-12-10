#!/bin/bash
# File: deploy.sh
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

set -euo pipefail

BACKUP_NODE="100.87.244.191"
BACKUP_USER="hvhoek"

SCRIPT_SRC="pi-backup/usr/local/bin/vloot-visser.sh"
ENV_SRC="pi-backup/usr/local/etc/vloot-visser.env"

echo "=== Vloot-Visser Deployment ==="
echo "Target host: $BACKUP_NODE"
echo "Target user: $BACKUP_USER"
echo ""

# 1. Verify files exist locally
if [ ! -f "$SCRIPT_SRC" ] || [ ! -f "$ENV_SRC" ]; then
    echo "Error: Local source files not found."
    exit 1
fi

# 2. Check if host is online
echo "Checking connection to $BACKUP_NODE..."
if ! ping -c 1 -W 2 "$BACKUP_NODE" > /dev/null; then
    echo "Error: Cannot ping $BACKUP_NODE. Is Tailscale running?"
    exit 1
fi
echo "Host is online."

# 3. Copy to /tmp
echo "Copying files to /tmp on $BACKUP_NODE..."
scp "$SCRIPT_SRC" "$BACKUP_USER@$BACKUP_NODE:/tmp/vloot-visser.sh"
scp "$ENV_SRC" "$BACKUP_USER@$BACKUP_NODE:/tmp/vloot-visser.env"

# 4. Move files to destinations on backup host
echo "Moving files to final destinations on backup host (requires sudo)..."
ssh -t "$BACKUP_USER@$BACKUP_NODE" "sudo mv /tmp/vloot-visser.sh /usr/local/bin/vloot-visser.sh && sudo chmod +x /usr/local/bin/vloot-visser.sh && sudo mv /tmp/vloot-visser.env /usr/local/etc/vloot-visser.env && sudo chmod 600 /usr/local/etc/vloot-visser.env"

echo ""
echo "Deployment successful!"
