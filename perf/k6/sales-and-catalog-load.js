import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  scenarios: {
    catalog_and_inventory_reads: {
      executor: 'ramping-vus',
      startVUs: 2,
      stages: [
        { duration: '20s', target: 15 },
        { duration: '40s', target: 30 },
        { duration: '15s', target: 0 },
      ],
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<250', 'p(99)<500'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/v1';
const ACCESS_TOKEN = __ENV.ACCESS_TOKEN || '';
const SHOP_ID = __ENV.SHOP_ID || '';

export default function () {
  const headers = {
    Authorization: `Bearer ${ACCESS_TOKEN}`,
    'X-Correlation-Id': `k6-load-${__VU}-${__ITER}`,
  };

  const searchRes = http.get(`${BASE_URL}/catalog/search?q=oil`, { headers });
  check(searchRes, {
    'catalog search returns 200': (r) => r.status === 200,
  });

  if (SHOP_ID) {
    const invRes = http.get(`${BASE_URL}/inventory/batches?shopId=${SHOP_ID}`, { headers });
    check(invRes, {
      'inventory list returns 200': (r) => r.status === 200,
    });
  }

  sleep(0.5);
}
