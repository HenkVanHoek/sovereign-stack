---
name: docker-stack-upgrade
description: Procedures for safe, zero-downtime upgrades of docker-compose services and schema migrations.
---

# Docker Stack Service Upgrades

This skill outlines best practices for pulling new Docker images, performing database schema migrations, and safely restarting containerized services.

## 1. Upgrade Preparation (Backup First)

Before upgrading any major service, trigger a manual backup:

```bash
/home/hvhoek/docker/backup_stack.sh
```

Ensure the backup was successful before proceeding.

## 2. Standard Upgrade Flow

For minor upgrades (e.g., standard patch releases):

```bash
# Pull new images
docker compose pull <service-name>

# Recreate container in background
docker compose up -d --remove-orphans <service-name>
```

Verify logs:
```bash
docker compose logs -f --tail=100 <service-name>
```

## 3. Database Schema Upgrades

Major upgrades (e.g. Nextcloud major versions, PostgreSQL versions) require database schema changes or data folder upgrades.

### Nextcloud Upgrades
Nextcloud should be upgraded incrementally (one major version at a time).
1. Pull the new version image.
2. Run database migration commands inside the container:
   ```bash
   docker exec -u www-data nextcloud-app php occ db:add-missing-indices
   docker exec -u www-data nextcloud-app php occ db:add-missing-primary-keys
   ```

### PostgreSQL Major Upgrades (e.g. Synapse Database)
PostgreSQL minor upgrades (e.g. 16.1 to 16.2) are drop-in. Major upgrades (e.g. 15 to 16) require a database migration:
1. Export a full dump of the database: `pg_dumpall`.
2. Stop the postgres container.
3. Move old postgres data directory: `mv postgres_data postgres_data_old`.
4. Update the postgres image version in `docker-compose.yaml`.
5. Start the new postgres container.
6. Import the sql dump.
