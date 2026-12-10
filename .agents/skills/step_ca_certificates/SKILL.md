---
name: step-ca-certificates
description: Guidelines for managing the Smallstep CA, renewing SSL certificates, registering new services, and troubleshooting SSL errors across the Sovereign Stack.
---

# Smallstep CA & SSL Certificate Management

This skill covers the maintenance and lifecycle of the internal certificate authority (Smallstep CA) protecting the services.

## 1. Environment Variables

Smallstep configuration is stored in `.env`:
- `STEP_CA_EMAIL`: Notification email.
- `STEPCA_PASSWORD`: Root CA password.
- `STEPCA_PROVISIONER_NAME`: Provisioner identifier.
- `STEPCA_PROVISIONER_PASSWORD`: Provisioner password.
- `STEP_CA_DNS_IP`: DNS server mapping (normally the Pi's IP).
- `STEPCAT_FINGERPRINT`: The certificate fingerprint.

## 2. Generating standard certificates

To generate a new certificate using the CLI:

```bash
step ca certificate "service.DOMAIN" service.crt service.key \
  --provisioner "hvh@freedom.nl" \
  --provisioner-password-file <(echo "PROVISIONER_PASSWORD") \
  --ca-url "https://192.168.178.118:9000" \
  --root ~/.step/certs/root_ca.crt
```

## 3. Renewing Certificates

Smallstep CA automated renewal handles most certificates. If a certificate needs manual renewal:

```bash
step ca renew service.crt service.key \
  --ca-url "https://192.168.178.118:9000" \
  --root ~/.step/certs/root_ca.crt
```

## 4. SSL Troubleshooting

If a browser or internal container reports untrusted certificate:
1. Verify the Step CA container is running:
   ```bash
   docker ps | grep step-ca
   ```
2. Check logs:
   ```bash
   docker logs step-ca
   ```
3. Verify that the root certificate is trusted by the host:
   ```bash
   step certificate inspect service.crt --short
   ```
