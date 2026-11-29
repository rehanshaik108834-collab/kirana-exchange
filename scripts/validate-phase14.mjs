import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const K6_SCRIPTS = [
  'perf/k6/sales-and-catalog-load.js',
  'perf/k6/swap-concurrency-stress.js',
  'perf/k6/groupbuy-window-burst.js',
];

const errors = [];

for (const rel of K6_SCRIPTS) {
  const full = resolve(rel);
  if (!existsSync(full)) {
    errors.push(`Missing k6 script: ${rel}`);
    continue;
  }
  const text = readFileSync(full, 'utf8');
  for (const required of ["from 'k6/http'", 'export const options', 'thresholds:', 'check(']) {
    if (!text.includes(required)) {
      errors.push(`${rel}: missing required k6 directive '${required}'`);
    }
  }
}

const jsonPath = resolve('docs/evaluation-results.json');
const mdPath = resolve('docs/evaluation-report.md');

if (!existsSync(jsonPath)) {
  errors.push('Missing generated docs/evaluation-results.json');
} else {
  const data = JSON.parse(readFileSync(jsonPath, 'utf8'));
  if (!data.resultsSha256 || !Array.isArray(data.seeds) || data.seeds.length < 3) {
    errors.push('docs/evaluation-results.json: missing resultsSha256 or insufficient seeds');
  }
  for (const sweepName of ['acceptanceRate', 'radiusKm', 'networkDensity']) {
    if (!Array.isArray(data.sweeps?.[sweepName]) || data.sweeps[sweepName].length < 3) {
      errors.push(`docs/evaluation-results.json: sweep '${sweepName}' incomplete`);
    }
  }
}

if (!existsSync(mdPath)) {
  errors.push('Missing generated docs/evaluation-report.md');
} else {
  const md = readFileSync(mdPath, 'utf8');
  if (!md.includes('Acceptance-Rate Sensitivity') || !md.includes('Cold-Start & Network Density')) {
    errors.push('docs/evaluation-report.md: missing expected evaluation sections');
  }
}

if (errors.length > 0) {
  console.error('PHASE 14 VALIDATION FAILED:');
  for (const e of errors) console.error(`  - ${e}`);
  process.exit(1);
}

console.log(
  `PHASE 14 VALIDATION PASSED: verified ${K6_SCRIPTS.length} k6 SLO scripts and multi-seed evaluation artifacts.`,
);
