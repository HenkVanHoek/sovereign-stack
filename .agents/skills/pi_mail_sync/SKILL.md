---
name: pi-mail-sync
description: Safely synchronize sovereign-stack configurations and operational scripts from the dev workstation to the live Raspberry Pi host (mail / 192.168.178.118). Performs mandatory drift inspection, remote backups, allowlist-based file sync, and remote Docker Compose validation. Activate when the user asks to sync, deploy, or update sovereign-stack files on the mail Pi.
---

# Sync Sovereign Stack to Pi (`mail`)

Because `/home/hvhoek/docker` on the Raspberry Pi (`mail`, `192.168.178.118` / Tailscale `100.73.81.103`) is a live operational runtime directory rather than a Git clone, synchronization must **never** blindly overwrite files or touch secrets/data volumes.

---

## 1. Safety Rules (Mandatory)

1. **Always inspect drift first:** Live hotfixes (such as upgraded image tags like `garage:v2.6.0`, `uptime-kuma:2`, or `redis:8-alpine`) may exist on `mail`. Always review the `diff` before overwriting `docker-compose.yaml` or scripts, and backport newer production image versions to the repository first if needed.
2. **Never overwrite host-specific secrets or state:** Exclude `.env`, `.env.*`, `.backup.env*`, `credentials.json`, `inventory.json`, `*.sql`, `*.crt`, `logs/`, `backups/`, and container data directories.
3. **Always create a remote backup first:** Save a timestamped backup of remote files before copying updates.
4. **Always validate remotely:** Run `docker compose config --quiet` on `mail` after syncing `docker-compose.yaml`.
5. **Never run destructive Docker commands unprompted:** Recreate containers (`docker compose up -d --remove-orphans`) only after verifying the diff and confirming with the user.

---

## 2. Helper Script Usage

The helper script [sync_to_mail.sh](file:///home/hvhoek/PycharmProjects/sovereign-stack/.agents/skills/pi_mail_sync/scripts/sync_to_mail.sh) defaults to **dry-run / diff inspection** mode:

```bash
# 1. Dry-run: check connectivity, show diff against mail, no remote changes
./.agents/skills/pi_mail_sync/scripts/sync_to_mail.sh

# 2. Apply sync: backup remote files, copy allowlisted scripts & docker-compose.yaml, validate compose
./.agents/skills/pi_mail_sync/scripts/sync_to_mail.sh --apply

# 3. Apply sync including docker-compose.yaml (if no conflicting live image upgrades exist) and restart changed containers
./.agents/skills/pi_mail_sync/scripts/sync_to_mail.sh --apply --with-compose --up
```

By default, `--apply` syncs operational scripts and reference files (`backup_stack.sh`, `clean_stack.sh`, `monitor_backup.sh`, `restore_stack.sh`, `update_nextcloud_apps.sh`, `update_signal_api.sh`, `verify_env.sh`, `check_env_consistency.sh`, `check_docker_socket.sh`, `wake_target.sh`, `run_task.sh`, `required_vars.yaml`, `version.py`, `vloot-visser.sh`). Pass `--with-compose` only after verifying `docker-compose.yaml` drift so live container versions on `mail` are never accidentally downgraded.

---

## 3. Manual Verification on `mail`

If you need to inspect or apply changes manually via SSH:

```bash
# Compare local vs live docker-compose.yaml
ssh hvhoek@192.168.178.118 "cat /home/hvhoek/docker/docker-compose.yaml" | diff -u - docker-compose.yaml

# Validate remote compose configuration
ssh hvhoek@192.168.178.118 "cd /home/hvhoek/docker && docker compose config --quiet && echo 'Compose valid'"

# Check live containers
ssh hvhoek@192.168.178.118 "docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}' | sort"
```
