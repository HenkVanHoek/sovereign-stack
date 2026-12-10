---
name: netbox-sync
description: Guidelines for synchronizing network discovery scans with NetBox using import_inventory.py and seed_netbox.py.
---

# NetBox Inventory Synchronization

This skill describes the process of running security scans and network mapping, and updating the NetBox database with the discovered hosts and services.

## 1. Prerequisites

- NetBox service running in Docker.
- `NETBOX_API_TOKEN` and `NETBOX_URL` correctly configured in `.env`.
- Network scanner tools installed (nmap, python libraries).

## 2. Running a Network Scan

To perform a subnet scan and discover active hosts:

```bash
python3 scan_network.py --subnet 192.168.178.0/24 --output nmap_scan.txt
```

## 3. Importing Scanned Inventory into NetBox

To parse nmap outputs and synchronize them with NetBox devices, prefixes, and IP addresses:

```bash
python3 import_inventory.py --input nmap_scan.txt
```

## 4. Troubleshooting API Connections

If connection to NetBox fails:
1. Verify the NetBox URL is reachable:
   ```bash
   curl -I http://localhost:8085/api/
   ```
2. Verify token authorization:
   ```bash
   curl -H "Authorization: Token YOUR_NETBOX_API_TOKEN" http://localhost:8085/api/status/
   ```
3. Check NetBox service status:
   ```bash
   docker compose ps netbox
   ```
