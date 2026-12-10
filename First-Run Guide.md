# First-Run Guide: Service Configuration & Trust (v4.5.0)

This guide covers the essential post-installation steps to ensure your **sovereign-stack** services are trusted, connected, and fully functional.

---

## 1. Certificate Strategy: Public vs. Internal Trust

The Sovereign Stack is designed to support a **Dual Certificate Strategy** using Nginx Proxy Manager (NPM):

**A. Public CAs (Let's Encrypt / Commercial CAs)**
For outward-facing services (such as Vaultwarden, NetBox, and Proxmox-hosted services proxied through NPM like Nextcloud and Forgejo), use the free **Let's Encrypt** integration built into NPM. This ensures that any device trusts your server out-of-the-box.

**B. Private Internal CA (Step-CA)**
For internal services not exposed to the internet, Sovereign Stack provides its own Certificate Authority (Step-CA). To trust these, you must install the Sovereign Root Certificate.

### 1.1 Export the Root Certificate
Run this on your Pi to prepare the certificate for transfer:

    cp ${DOCKER_ROOT}/step-ca/certs/root_ca.crt ~/root_ca.crt

Transfer this file to your device via SFTP or USB.

### 1.2 Installation per Device Type
* **Windows:** Double-click root_ca.crt → Install Certificate → Local Machine → Place in "Trusted Root Certification Authorities".
* **Android:** Settings → Security → Encryption & credentials → Install a certificate → CA certificate.
* **iOS:** Settings → General → About → Certificate Trust Settings → Enable full trust for the Sovereign Root CA.

---

## 2. DNS Strategy: Split-Horizon Configuration

To ensure seamless access at home and on the road, follow the Split-Horizon approach.

### 2.1 External DNS (Public)
At your domain provider (e.g., Freedom Internet), set these records:
* **A Record:** Host @ → points to your Public WAN IP.
* **CNAME Record:** Host * → points to your root domain (e.g., piselfhosting.com).

### 2.2 Internal DNS (AdGuard Home)
Inside your network, bypass the internet for better speed and reliability:
1. Access AdGuard Home at http://adguardhome:3000.
2. Go to **Filters → DNS Rewrites**.
3. Add: *.yourdomain.com → IP: 192.168.178.x (Your Pi's internal IP).

---

## 3. Mail Architecture & Alerts

The stack uses two separate paths for email notifications.

### 3.1 Host-Level Alerts (msmtp)
System alerts (Backups, Signal API updates) use the forwarder on the Pi host. Verify the connection:

    echo "Sovereign Stack: Host Alert Test" | msmtp your-email@provider.com

### 3.2 Container SMTP
Containerized services (such as Alert/Notification services, as well as Nextcloud on the dedicated Proxmox VM) connect to external SMTP relays via credentials in their `.env` configuration.

---

## 4. Proxmox-Migrated Services (Nextcloud, CoTurn, Euro-Office)

> **Architecture Note:** **Nextcloud**, **CoTurn (STUN/TURN)**, **Notify Push**, **Euro-Office Document Server**, and **Forgejo** have been migrated from the local Pi `docker-compose.yaml` to dedicated Proxmox VMs/LXCs (`nextcloud-prod` VM 150 and `forgejo-server` LXC 106). On the Pi, NPM continues to reverse-proxy public HTTPS traffic to those hosts.

For Euro-Office Document Server setup and NPM reverse-proxy integration details, see [docs/EURO_OFFICE.md](docs/EURO_OFFICE.md).

---

## 5. Infrastructure Discovery (NetBox)

The Sovereign Stack automatically maps your infrastructure to NetBox.
1. **Initialize:** Run ./run_task.sh python3 infra_scanner.py.
2. **Superuser:** Create your admin account for the UI:

    docker exec -it netbox /opt/netbox/netbox/manage.py createsuperuser

---

## 6. Matrix Architecture

The stack supports two Matrix hosting options:

### Option A: External Synapse (Default)
Following **ADR 0001**, local Matrix hosting (Conduit) was removed.
1. Traffic for matrix.yourdomain.com should be routed via NPM to your external Synapse node.
2. Verify the federation endpoint:
   curl -v [https://matrix.yourdomain.com/.well-known/matrix/server](https://matrix.yourdomain.com/.well-known/matrix/server)

### Option B: Local Synapse (Optional)
To host Matrix locally on the Pi:
1. Generate SYNAPSE_SECRET_KEY and SYNAPSE_DB_PASSWORD in .env
2. Uncomment synapse, element, and pushmatrix services in docker-compose.yaml
3. Configure NPM proxy for matrix.yourdomain.com
4. Create first user: docker exec -it synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
5. Enable pushmatrix after creating the synapse user

---

## 7. Homarr Dashboard Integration

| Service            | Internal Docker URL            | Official Source                                                                                      | Status             |
|:-------------------|:-------------------------------|:-----------------------------------------------------------------------------------------------------|:-------------------|
| **Homarr**         | http://homarr:7575             | [https://homarr.dev](https://homarr.dev)                                                             | Active             |
| **Nextcloud**      | N/A (Proxmox VM 150)           | [https://nextcloud.com](https://nextcloud.com)                                                       | Migrated (Proxmox) |
| **Vaultwarden**    | http://vaultwarden:80          | [https://github.com/dani-garcia/vaultwarden](https://github.com/dani-garcia/vaultwarden)             | Active             |
| **Forgejo**        | N/A (Proxmox LXC 106)          | [https://forgejo.org](https://forgejo.org)                                                           | Migrated (Proxmox) |
| **NetBox**         | http://netbox:8085             | [https://netboxlabs.com](https://netboxlabs.com)                                                     | Active             |
| **AdGuard Home**   | http://adguardhome:3000        | [https://adguard.com/adguard-home.html](https://adguard.com/adguard-home.html)                       | Active             |
| **Home Assistant** | http://homeassistant:8123      | [https://home-assistant.io](https://home-assistant.io)                                               | Active             |
| **Frigate**        | http://frigate:5000            | [https://frigate.video](https://frigate.video)                                                       | Active             |
| **UniFi**          | https://unifi:8443             | [https://ui.com](https://ui.com)                                                                     | Active             |
| **Signal-API**     | http://signal-api:8080         | [https://github.com/bbernhard/signal-cli-rest-api](https://github.com/bbernhard/signal-cli-rest-api) | Active             |
| **Matrix Synapse** | http://synapse:8008            | [https://matrix.org](https://matrix.org)                                                             | Commented          |
| **Element Web**    | http://element:80              | [https://element.io](https://element.io)                                                             | Commented          |
| **Pushmatrix**     | http://pushmatrix:8571         | [https://github.com/bonukai/pushmatrix](https://github.com/bonukai/pushmatrix)                       | Commented          |
| **Grafana**        | http://grafana:3000            | [https://grafana.com](https://grafana.com)                                                           | Active             |
| **Loki**           | http://loki:3100               | [https://grafana.com/oss/loki](https://grafana.com/oss/loki)                                         | Active             |
| **Alloy**          | (collector)                    | [https://grafana.com/oss/alloy](https://grafana.com/oss/alloy)                                       | Active             |
| **Uptime Kuma**    | http://uptime-kuma:3001        | [https://github.com/louislam/uptime-kuma](https://github.com/louislam/uptime-kuma)                   | Active             |
| **Euro-Office**    | N/A (Proxmox VM 150)           | [https://github.com/euro-office/documentserver](https://github.com/euro-office/documentserver)       | Migrated (Proxmox) |

---

## 8. Grafana Access

**URL:** http://grafana.piselfhosting.com (via NPM) or http://\<pi-ip\>:3200

**Default credentials:**
- Username: `admin`
- Password: Set in `.env` (GRAFANA_PASSWORD)

**First-time setup:**
1. Login with default credentials
2. Add Loki as datasource: http://loki:3100
3. Import dashboards or create your own

---

## 9. Verifying the Sovereign Guards

Perform a manual "Pre-flight" check to ensure integrity:
1. **The Sentinel:** Run ./verify_env.sh. It must exit silently.
2. **Identity Guard:** Try running ./backup_stack.sh with sudo. It should be blocked.
3. **The Janitor:** Check if S3 mounts have correct permissions (UID 33/1000).

---
*This documentation is part of the Sovereign Stack project.
Copyright (c) 2026 Henk van Hoek. Licensed under the GNU GPL-3.0.*
