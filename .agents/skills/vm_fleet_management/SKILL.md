---
name: vm-fleet-management
description: Guidelines for deploying, configuring, and migrating fleet VMs to Proxmox. Covers setting up SSH keys, passwordless sudo, and testing remote docker executions.
---

# Fleet VM Management and Provisioning

This skill provides step-by-step procedures to provision and integrate new or migrated virtual machines (VMs) on the Proxmox server with the Sovereign Stack fleet.

## 1. SSH Public Key Authentication Setup

The backup host (Pi) must be able to connect to the fleet VMs without password prompts.

On the backup host (`192.168.178.118`), copy the SSH public key to the target VM:

```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub hvhoek@<VM_IP_OR_TAILSCALE_IP>
```

Verify connection:
```bash
ssh -i ~/.ssh/id_ed25519 -o StrictHostKeyChecking=accept-new hvhoek@<VM_IP_OR_TAILSCALE_IP> "hostname"
```

## 2. Passwordless Sudo Setup (Crucial for Backups)

The backup script runs `sudo docker exec` and `sudo rsync` commands. Thus, the user must have passwordless `sudo` privileges.

On the target VM, run:

```bash
# Add sudoers rule for the hvhoek user
echo "hvhoek ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/hvhoek

# Restrict permissions on the sudoers file
sudo chmod 0440 /etc/sudoers.d/hvhoek
```

Verify that sudo works without password:
```bash
sudo -n true
```
If it exits with status `0` and asks for no password, it is correct.

## 3. Tailscale Mesh Setup

If the VM was moved or recreated, ensure Tailscale is running and connected to the tailnet:

```bash
# Check status
tailscale status

# Start and authenticate if necessary
sudo tailscale up --accept-routes
```

Verify connection to/from the backup host using the `100.x.y.z` Tailscale IP.
