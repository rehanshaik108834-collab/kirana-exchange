import http from 'k6/http';
import { check, sleep } from 'k6';

/**
 * Group-buy cutoff burst test: multiple shops commit quantities concurrently before window closure.
 */
export const options = {
  scenarios: {
    cutoff_commitments: {
      executor: 'constant-vus',
      vus: 10,
      duration: '20s',
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.02'],
    http_req_duration: ['p(95)<350'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/v1';
const ACCESS_TOKEN = __ENV.ACCESS_TOKEN || '';
const WINDOW_ID = __ENV.WINDOW_ID || '';
const PRODUCT_ID = __ENV.PRODUCT_ID || '';
const SHOP_STATE = __ENV.SHOP_STATE || 'Telangana';

export default function () {
  const headers = {
    Authorization: `Bearer ${ACCESS_TOKEN}`,
    'Content-Type': 'application/json',
    'Idempotency-Key': `k6-gb-${__VU}-${__ITER}`,
    'X-Correlation-Id': `k6-gb-burst-${__VU}-${__ITER}`,
  };

  const body = JSON.stringify({
    productId: PRODUCT_ID,
    qty: 5 + (__ITER % 10),
    shopState: SHOP_STATE,
  });

  const res = http.put(`${BASE_URL}/groupbuy/windows/${WINDOW_ID}/commitments`, body, { headers });
  check(res, {
    'commitment accepted (200/201) or window closed (409)': (r) =>
      r.status === 200 || r.status === 201 || r.status === 409,
  });

  sleep(0.3);
}
