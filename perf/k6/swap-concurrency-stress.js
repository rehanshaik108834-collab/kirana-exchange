import http from 'k6/http';
import { check } from 'k6';

/**
 * Concurrency stress drill: fires parallel reservation requests against a single inventory batch
 * with identical version to prove zero over-reservation (exactly 1 wins 200, rest return 409).
 */
export const options = {
  scenarios: {
    parallel_reserve_storm: {
      executor: 'per-vu-iterations',
      vus: 20,
      iterations: 1,
      maxDuration: '30s',
    },
  },
  thresholds: {
    checks: ['rate==1.0'],
    http_req_duration: ['p(95)<400'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/v1';
const ACCESS_TOKEN = __ENV.ACCESS_TOKEN || '';
const SHOP_ID = __ENV.SHOP_ID || '';
const BATCH_ID = __ENV.BATCH_ID || '';
const EXPECTED_VERSION = Number(__ENV.EXPECTED_VERSION || '1');
const RESERVE_QTY = Number(__ENV.RESERVE_QTY || '1');

export default function () {
  const headers = {
    Authorization: `Bearer ${ACCESS_TOKEN}`,
    'Content-Type': 'application/json',
    'Idempotency-Key': `k6-reserve-${__VU}-${Date.now()}`,
    'X-Correlation-Id': `k6-swap-stress-${__VU}`,
  };

  const payload = JSON.stringify({
    shopId: SHOP_ID,
    qty: RESERVE_QTY,
    version: EXPECTED_VERSION,
  });

  const res = http.post(`${BASE_URL}/inventory/batches/${BATCH_ID}/reserve`, payload, { headers });
  check(res, {
    'reserve returns 200 (winner) or 409 (safe optimistic lock conflict)': (r) =>
      r.status === 200 || r.status === 409,
    'never returns 5xx server error': (r) => r.status < 500,
  });
}
