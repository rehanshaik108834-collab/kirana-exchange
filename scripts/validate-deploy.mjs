import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const REQUIRED_DBS = [
  'auth_db',
  'shop_db',
  'catalog_db',
  'inventory_db',
  'forecast_db',
  'swap_db',
  'saga_db',
  'groupbuy_db',
  'notify_db',
  'analytics_db',
];

const SCRIPTS = [
  'infra/deploy/setup-vm.sh',
  'infra/deploy/backup-postgres.sh',
  'infra/deploy/restore-postgres.sh',
  'infra/deploy/deploy-and-rollback.sh',
];

const errors = [];

for (const rel of SCRIPTS) {
  const full = resolve(rel);
  if (!existsSync(full)) {
    errors.push(`Missing deploy script: ${rel}`);
    continue;
  }
  const content = readFileSync(full, 'utf8');
  if (!content.includes('set -euo pipefail')) {
    errors.push(`${rel}: must enable strict mode (set -euo pipefail)`);
  }
}

for (const rel of ['infra/deploy/backup-postgres.sh', 'infra/deploy/restore-postgres.sh']) {
  const text = readFileSync(resolve(rel), 'utf8');
  for (const db of REQUIRED_DBS) {
    if (!text.includes(db)) {
      errors.push(`${rel}: missing database '${db}'`);
    }
  }
  if (!text.includes('checksums.sha256')) {
    errors.push(`${rel}: missing SHA-256 checksum verification`);
  }
}

const deployScript = readFileSync(resolve('infra/deploy/deploy-and-rollback.sh'), 'utf8');
for (const token of ['.previous_image_tag', 'rollback', '/healthz', '/v1/auth/health']) {
  if (!deployScript.includes(token)) {
    errors.push(`infra/deploy/deploy-and-rollback.sh: missing '${token}'`);
  }
}

const dashPath = resolve('infra/grafana/provisioning/dashboards/kirana-overview.json');
try {
  const dash = JSON.parse(readFileSync(dashPath, 'utf8'));
  if (!dash.uid || !Array.isArray(dash.panels) || dash.panels.length < 3) {
    errors.push('kirana-overview.json: invalid dashboard schema or missing panels');
  }
} catch (err) {
  errors.push(`kirana-overview.json: invalid JSON (${err.message})`);
}

const composeText = readFileSync(resolve('infra/docker-compose.prod.yml'), 'utf8');
for (const token of [
  'GF_AUTH_ANONYMOUS_ENABLED',
  'GF_USERS_ALLOW_SIGN_UP',
  './grafana/provisioning:/etc/grafana/provisioning:ro',
  '127.0.0.1:8080:8080',
]) {
  if (!composeText.includes(token)) {
    errors.push(`infra/docker-compose.prod.yml: missing hardening directive '${token}'`);
  }
}

if (errors.length > 0) {
  console.error('DEPLOY VALIDATION FAILED:');
  for (const e of errors) console.error(`  - ${e}`);
  process.exit(1);
}

console.log(
  `DEPLOY VALIDATION PASSED: verified ${SCRIPTS.length} strict deploy/backup/rollback scripts, all 10 DBs, Grafana provisioning, and Compose hardening.`,
);
