# Kirana Exchange

[![CI Pipeline](https://github.com/rehanshaik108834-collab/kirana-exchange/actions/workflows/ci.yml/badge.svg)](https://github.com/rehanshaik108834-collab/kirana-exchange/actions/workflows/ci.yml)
[![Container Build & GHCR](https://github.com/rehanshaik108834-collab/kirana-exchange/actions/workflows/cd-containers.yml/badge.svg)](https://github.com/rehanshaik108834-collab/kirana-exchange/actions/workflows/cd-containers.yml)
[![NestJS](https://img.shields.io/badge/NestJS-12-E0234E?logo=nestjs&logoColor=white)](https://nestjs.com/)
[![React](https://img.shields.io/badge/React-19%20PWA-61DAFB?logo=react&logoColor=black)](https://react.dev/)
[![FastAPI](https://img.shields.io/badge/FastAPI-Python%203.12-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Redis](https://img.shields.io/badge/Redis-7-DC382D?logo=redis&logoColor=white)](https://redis.io/)
[![RabbitMQ](https://img.shields.io/badge/RabbitMQ-3.13-FF6600?logo=rabbitmq&logoColor=white)](https://www.rabbitmq.com/)

**Kirana Exchange** is an event-driven, offline-first microservices platform helping India's neighbourhood grocery stores (_kiranas_) eliminate dead stock, prevent stockouts, forecast weekly SKU demand, execute GST-compliant peer-to-peer stock swaps, and pool distributor group-buy orders.

---

## Architecture & Engineering Highlights

- **Strict Database-per-Service (10 Isolated PostgreSQL Databases):** `auth_db`, `shop_db`, `catalog_db`, `inventory_db`, `forecast_db`, `swap_db`, `saga_db`, `groupbuy_db`, `notify_db`, and `analytics_db` with zero cross-database joins.
- **Transactional Outbox & Idempotent Consumers:** Atomic PostgreSQL `outbox_events` publishing with RabbitMQ publisher confirms, tiered retry queues (`5s -> 30s -> 300s`), `processed_messages` deduplication, and a non-destructive DLQ inspect/replay CLI.
- **Distributed Swap Saga & Concurrency Safety:** Orchestrated stock reservation, 6-digit salted SHA-256 handover PIN verification, GST swap invoice PDF generation, optimistic locking (`version`) + atomic SQL stock guards, and `pg_try_advisory_xact_lock` for group-buy window closures.
- **ML Demand Forecasting & Swap Matching (Python/FastAPI):** LightGBM + Croston/SBA intermittent-demand ensemble with 14-day moving average fallback, expiry/dead-stock risk alerts, and same-state geospatial swap matching.
- **Offline-First Multilingual React 19 PWA:** IndexedDB mutation queue (`offline_mutation_queue`), barcode scanner (`@zxing/browser`), live SSE streams, Leaflet maps, Recharts analytics, and full **English / Hindi / Telugu** i18n parity.
- **Defense-in-Depth Hardening:** Per-service `opossum` circuit breakers, HMAC-SHA256 signed internal service headers (`X-Internal-Signature`), Argon2id hashing, Redis JWT denylist & token-bucket rate limiting, OWASP headers, Gitleaks + Trivy CI gates, and non-root multi-stage Docker images published to GHCR.

---

## Service Topology

| Service                | Runtime                       |  Port  | Database       | Responsibility                                                       |
| :--------------------- | :---------------------------- | :----: | :------------- | :------------------------------------------------------------------- |
| `web-app`              | React 19 + Unprivileged Nginx | `8080` | IndexedDB      | Offline PWA, reverse proxy, unbuffered SSE                           |
| `api-gateway`          | NestJS                        | `3001` | Redis          | JWT auth, rate limiting, `opossum` circuit breakers, HMAC signing    |
| `auth-service`         | NestJS                        | `3002` | `auth_db`      | Argon2id auth, RBAC, lockout, rotating refresh tokens                |
| `shop-service`         | NestJS                        | `3003` | `shop_db`      | Shop geo profiles, reputation scoring, swap dispute queue            |
| `catalog-service`      | NestJS                        | `3004` | `catalog_db`   | Master SKU catalog (`pg_trgm` fuzzy search + Redis cache-aside)      |
| `inventory-service`    | NestJS                        | `3005` | `inventory_db` | Batches, sales, optimistic locking, saga stock reserve/commit        |
| `forecast-service`     | Python / FastAPI              | `3006` | `forecast_db`  | 7-day demand forecasting, dead-stock & expiry risk scoring           |
| `swap-service`         | NestJS                        | `3007` | `swap_db`      | Same-state surplus listings, offers, Redis `GEOSEARCH` + fallback    |
| `swap-matcher`         | Python Worker                 |   —    | —              | RabbitMQ worker scoring nearby surplus-to-shortage matches           |
| `saga-orchestrator`    | NestJS                        | `3008` | `saga_db`      | Distributed swap saga, dual-PIN handover, GST PDF invoices, SSE      |
| `groupbuy-service`     | NestJS                        | `3009` | `groupbuy_db`  | Pooled buying windows, tiered pricing, exact paise landed-cost split |
| `notification-service` | NestJS                        | `3010` | `notify_db`    | Live SSE alerts, MailHog/SMTP emails, Redis daily caps & batching    |
| `analytics-simulator`  | Python / FastAPI              | `3011` | `analytics_db` | CQRS admin map/metrics projections & paired simulation experiments   |

---

## Paired With/Without-Exchange Evaluation Highlights

Deterministically reproduced across 5 paired seeds (`[11, 22, 33, 42, 77]`, 60-day horizon, 15 SKUs/shop — full tables and SHA-256 manifest in [`docs/evaluation-report.md`](docs/evaluation-report.md)):

| Scenario                                   | Swaps (mean ± sd) | Dead Stock Reduction | Stockout Reduction | Cash Released (INR) | Group-Buy Savings (INR) |
| :----------------------------------------- | :---------------: | :------------------: | :----------------: | :-----------------: | :---------------------: |
| **Baseline (15 shops, 0.45 accept, 5 km)** |    58.8 ± 8.2     | **55.97% ± 11.32%**  | **21.47% ± 2.21%** |      ₹8,342.01      |       ₹157,162.18       |
| **High Adoption (15 shops, 0.65 accept)**  |    67.0 ± 13.8    |  **64.79% ± 7.94%**  | **25.10% ± 4.51%** |      ₹9,870.64      |       ₹157,162.18       |
| **Cold Start (4 shops, 0.45 accept)**      |    12.2 ± 2.6     | **44.02% ± 14.05%**  | **19.26% ± 7.71%** |      ₹1,789.90      |       ₹36,328.35        |
| **Dense Network (30 shops, 0.45 accept)**  |   144.8 ± 34.8    |  **72.50% ± 6.49%**  | **26.67% ± 6.86%** |     ₹22,236.77      |       ₹317,397.41       |

---

## Quickstart & Operations

### Local Development

```bash
docker compose -f infra/docker-compose.yml up -d
pnpm install
pnpm --filter @kirana/common build
pnpm --filter @kirana/web-app dev
```

### Production Container Stack (GHCR / Docker Compose)

```bash
cp infra/.env.prod.example infra/.env.prod
# Fill in strong secrets in infra/.env.prod, then:
docker compose -f infra/docker-compose.prod.yml --env-file infra/.env.prod up -d
```

### Verification, Load Tests & Operations Runbooks

- **Unit & Security Tests:** `pnpm --filter @kirana/api-gateway test`, `pnpm --filter @kirana/web-app test`, `node scripts/security-check.mjs`
- **Playwright E2E Suite:** `pnpm --filter @kirana/web-app test:e2e` (type-check: `pnpm --filter @kirana/web-app typecheck:e2e`)
- **k6 Load & Concurrency SLO Suite:** `perf/k6/sales-and-catalog-load.js`, `perf/k6/swap-concurrency-stress.js`, `perf/k6/groupbuy-window-burst.js`
- **Operational Runbooks:**
  - [`docs/chaos-drills.md`](docs/chaos-drills.md) — Fault-injection matrix & DLQ inspect/replay CLI
  - [`docs/security-audit-gate5.md`](docs/security-audit-gate5.md) — OWASP Top 10 & Go/No-Go Gate #5 sign-off
  - [`docs/deployment-runbook-gate6.md`](docs/deployment-runbook-gate6.md) — Ubuntu 24.04 HTTPS bootstrap, 10-DB `pg_dump` backups/restore, SHA-tag rollback & Grafana provisioning
  - [`docs/evaluation-report.md`](docs/evaluation-report.md) — Multi-seed paired sensitivity & cold-start results
