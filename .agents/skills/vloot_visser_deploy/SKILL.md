---
name: vloot-visser-deploy
description: Guidelines and scripts to deploy or update the vloot-visser.sh backup script and vloot-visser.env config file on the pi-backup host. Activate this skill when the user requests to deploy, sync, or install the fleet backup configurations.
---

# Deploy Vloot-Visser to Pi-Backup Skill

This skill outlines the workflow to securely copy and configure the `vloot-visser` fleet backup files onto the `pi-backup` host.

## 1. Prerequisites

- SSH credentials for `hvhoek` on the `pi-backup` host (`100.87.244.191`).
- Sudo privileges for `hvhoek` on the `pi-backup` host to write to `/usr/local/bin` and `/usr/local/etc`.
- Optional: Passwordless SSH keys set up from the dev machine to the `pi-backup` host (`ssh-copy-id hvhoek@100.87.244.191`).

## 2. Deployment Workflow

Since target folders `/usr/local/bin` and `/usr/local/etc` are root-owned, you cannot copy files directly into them. Instead, copy to `/tmp` first and then move them with `sudo`.

### Step 1: Copy files to `/tmp` on the backup node
Execute `scp` to copy the files to the `/tmp` folder:
```bash
# Copy the backup script
scp pi-backup/usr/local/bin/vloot-visser.sh hvhoek@100.87.244.191:/tmp/vloot-visser.sh

# Copy the configuration file
scp pi-backup/usr/local/etc/vloot-visser.env hvhoek@100.87.244.191:/tmp/vloot-visser.env
```

### Step 2: Move files to system directories and set permissions
Run an SSH command to move the files into their final locations and configure executable permissions:
```bash
ssh -t hvhoek@100.87.244.191 "sudo mv /tmp/vloot-visser.sh /usr/local/bin/vloot-visser.sh && sudo chmod +x /usr/local/bin/vloot-visser.sh && sudo mv /tmp/vloot-visser.env /usr/local/etc/vloot-visser.env && sudo chmod 600 /usr/local/etc/vloot-visser.env"
```

### Step 3: Verify the deployment
Check if the files were successfully copied and have correct permissions:
```bash
ssh hvhoek@100.87.244.191 "ls -la /usr/local/bin/vloot-visser.sh /usr/local/etc/vloot-visser.env"
```

---

## 3. Automation Script

A helper script is provided to automate this flow:
[.agents/skills/vloot_visser_deploy/scripts/deploy.sh](file:///home/hvhoek/PycharmProjects/sovereign-stack/.agents/skills/vloot_visser_deploy/scripts/deploy.sh)
