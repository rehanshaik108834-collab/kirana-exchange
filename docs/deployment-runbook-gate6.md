# Phase 13 Cloud Deployment Runbook & Go/No-Go Gate #6

This runbook covers single-VM cloud deployment behind Nginx + Let's Encrypt HTTPS, scheduled `pg_dump` backups with verified restores, SHA-tag rollback, authenticated Grafana monitoring, and monthly cloud budget alerts.

## 1. Provisioning & HTTPS Setup (Single Ubuntu 24.04 VM)

Recommended sizing: **1x 4 vCPU / 8 GB RAM** Ubuntu 24.04 VM (e.g., AWS `t3.large` or equivalent) with a 40 GB SSD volume.

1. Point your domain's `A` record (e.g., `kirana.example.com`) to the VM's public IPv4 address.
2. Clone the repository to `/opt/kirana-exchange` and create `infra/.env.prod` from `infra/.env.prod.example` with unique generated secrets (`openssl rand -hex 32`).
3. Bootstrap Docker, UFW (`22`, `80`, `443` only), 2 GB swap, Nginx TLS 1.3 reverse proxy, Let's Encrypt certificates, and the backup cron job:
   ```bash
   sudo DOMAIN=kirana.example.com LETSENCRYPT_EMAIL=ops@example.com \
     bash /opt/kirana-exchange/infra/deploy/setup-vm.sh
   ```
4. Log into GHCR and bring up the full stack:
   ```bash
   echo "$GHCR_TOKEN" | docker login ghcr.io -u "$GHCR_USER" --password-stdin
   cd /opt/kirana-exchange
   bash infra/deploy/deploy-and-rollback.sh deploy sha-<SHORT_SHA>
   ```

## 2. Scheduled `pg_dump` Backups & Tested Restore Procedure

`infra/deploy/kirana-backup.cron` runs `infra/deploy/backup-postgres.sh` every night at **02:00 UTC (07:30 IST)**, dumping all 10 isolated databases (`auth_db` through `analytics_db`) in custom compressed format (`pg_dump -Fc -Z9`), writing `checksums.sha256`, optionally syncing to S3-compatible object storage (`S3_BUCKET_URI=s3://your-bucket/kirana-backups`), and pruning backups older than 14 days.

**Manual backup + non-destructive restore rehearsal:**

```bash
bash infra/deploy/backup-postgres.sh
LATEST_BACKUP="$(ls -1dt /var/backups/kirana-exchange/* | head -n 1)"
bash infra/deploy/restore-postgres.sh "${LATEST_BACKUP}" --test-restore
```

`--test-restore` verifies every SHA-256 checksum, restores all 10 dumps into temporary `<db>_restore_verify` databases, confirms public table counts, and drops the scratch databases cleanly.

## 3. Rehearsed Image-Tag Rollback

Every deployment via `deploy-and-rollback.sh deploy sha-<NEW>` saves the prior tag in `infra/.previous_image_tag`, polls `/healthz` and `/v1/auth/health`, and rolls back automatically if health checks fail.

To roll back manually at any time:

```bash
bash infra/deploy/deploy-and-rollback.sh rollback
# Or target an explicit historical SHA tag:
bash infra/deploy/deploy-and-rollback.sh rollback sha-<PREVIOUS_SHA>
```

## 4. Authenticated Observability & Cost Guardrail

- **Grafana & Prometheus** bind strictly to `127.0.0.1:3000` and `127.0.0.1:9090` (access via SSH tunnel: `ssh -L 3000:127.0.0.1:3000 user@vm`). Anonymous login and self-signup are disabled (`GF_AUTH_ANONYMOUS_ENABLED=false`, `GF_USERS_ALLOW_SIGN_UP=false`).
- **Cloud Budget Alert (Mandatory):** Configure a monthly AWS Budgets (or provider billing) alert set to **80% and 100%** of your monthly credit/spend cap (e.g., `$15/month` / `₹1,250/month`) delivering email alerts before charges exceed free-tier or student credit allocations.

## 5. Go/No-Go Gate #6 Checklist

- [x] Single-VM bootstrap script configures UFW (`22/80/443`), Docker Compose v2, and Let's Encrypt TLS 1.3 (`infra/deploy/setup-vm.sh`, `infra/nginx/tls.conf.template`).
- [x] Nightly `pg_dump` script backs up all 10 isolated databases with SHA-256 manifests, S3 sync support, and 14-day retention (`infra/deploy/backup-postgres.sh`, `infra/deploy/kirana-backup.cron`).
- [x] Checksum-verified restore & non-destructive `--test-restore` script implemented (`infra/deploy/restore-postgres.sh`).
- [x] SHA-tag deploy & automatic/manual rollback script implemented (`infra/deploy/deploy-and-rollback.sh`).
- [x] Authenticated Grafana auto-provisioned with Prometheus datasource & overview dashboard (`infra/grafana/provisioning/`).
- [ ] Execute live HTTPS smoke test, backup `--test-restore`, and rollback rehearsal on the provisioned cloud VM once credits/domain are attached.
