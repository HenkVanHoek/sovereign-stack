---
name: restore-stack
description: Guidelines and routines to validate and execute a full system restore from the encrypted backups of the Sovereign Stack. Activate this skill when the user requests a restore or validation of backups.
---

# Restore Sovereign Stack from Encrypted Backups

This skill outlines the procedures for decrypting, extracting, and restoring the Sovereign Stack Docker environment and database configurations from the `.tar.gz.enc` archives.

## 1. Prerequisites

- The decryption key `BACKUP_ENCRYPTION_KEY` configured in `.env`.
- Sufficient disk space on the target machine (use `df -h`).
- Docker and Docker Compose installed on the target machine.

## 2. Decrypting the Backup Archive

Backups are encrypted using AES-256-CBC with PBKDF2. To decrypt a backup:

```bash
# Decrypt the archive
openssl enc -d -aes-256-cbc -salt -pbkdf2 \
  -in /path/to/sovereign_stack_YYYYMMDD_HHMMSS.tar.gz.enc \
  -out /tmp/sovereign_stack_restore.tar.gz \
  -k "YOUR_BACKUP_ENCRYPTION_KEY"
```

## 3. Extracting the Backup

Extract the decrypted archive to the project root directory (e.g., `/home/hvhoek/docker`):

```bash
# Extract files
sudo tar -xzf /tmp/sovereign_stack_restore.tar.gz -C /home/hvhoek/docker
```

## 4. Restoring Databases

### A. Local MariaDB Database (Nextcloud, Forgejo, etc.)
Import the SQL dump back into the local database container:

```bash
# Copy the SQL dump into the container
docker cp /home/hvhoek/docker/all_databases.sql nextcloud-db:/tmp/all_databases.sql

# Restore the database
docker exec -it nextcloud-db mariadb -u root -p"YOUR_DB_ROOT_PASSWORD" -e "source /tmp/all_databases.sql"
```

### B. Remote Synapse Database
Find the database dump file in the restored directory (under `remote_synapse/<instance_name>_db_dump.sql`):

```bash
# Copy SQL dump to the database container
docker cp /home/hvhoek/docker/remote_synapse/synapse/synapse_db_dump.sql synapse_db:/tmp/db_dump.sql

# Restore DB
docker exec -it synapse_db psql -U synapse -d synapse -f /tmp/db_dump.sql
```

## 5. Post-Restore Verification
1. Verify container status:
   ```bash
   docker ps -a
   ```
2. Verify Nextcloud file permissions:
   ```bash
   ./fix-nextcloud-perms.sh
   ```
