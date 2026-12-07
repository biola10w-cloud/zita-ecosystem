# TapDesk merchant API

Independent backend for the Nigeria merchant app. It is separate from the ZITA reading service and uses its own PostgreSQL database/schema. `PAYMENT_PROVIDER=mock` is only a local simulation; it never charges a card or moves funds. Production startup refuses mock mode.

## Local setup

1. Install Node.js 20+ and Docker Desktop.
2. From this folder, run `npm install` and create `.env` from `.env.example`.
3. Set a local-only `JWT_SECRET` with at least 32 characters and keep `.env` out of source control.
4. Start the isolated database: `docker compose up -d`.
5. Set `DATABASE_URL=postgresql://merchant_app:local-dev-only@localhost:5434/merchant_app?schema=public` in `.env`.
6. Generate the dedicated Prisma client and apply the initial migration: `npm run db:generate`, then `npm run db:migrate`.
7. Start the service: `npm run dev`, then open `http://localhost:4100`.

The Flutter client lives at `../../tap-to-pay-prototype/mobile`. Install Flutter 3.4+ there, run `flutter pub get`, and generate Android/iOS platform wrappers as described in its README. Create a merchant account; it will be pending partner review. For a local walkthrough, use **Explore the demo**; its simulated payments live only in memory. The API-connected app can register/sign in, read merchant payment/payout data, and request refunds. Live Tap to Pay requires partner approval, an API-generated session, and an installed institution SDK bridge.

## API outline

- `POST /v1/auth/register`, `POST /v1/auth/login`, `GET /v1/me`
- `POST /v1/payments`, `GET /v1/payments`, `GET /v1/payments/:paymentId`
- `POST /v1/payments/:paymentId/refunds`, `GET /v1/refunds`, `GET /v1/payouts`
- `POST /v1/webhooks/:providerName` (HMAC-signed; payment and refund event contract, mock route only until a partner adapter is built)
- `GET /health`

Money is stored as integer kobo. API responses include integer `amountKobo` and display-only `amountNaira`. Every merchant-scoped query is constrained by the authenticated merchant ID. Payment and refund creation use merchant-scoped idempotency keys; refund amounts are reserved under a database row lock before the provider call. The Flutter shell is in `../../tap-to-pay-prototype/mobile`.

## Bank/financial-institution integration boundary

The provider interface is in `src/provider.ts`. Replace `PartnerNotConfiguredProvider` with the selected partner's implementation after receiving its contract, sandbox, webhook signing scheme, acquiring flow, and approved phone SDK. A live adapter may return an allowlisted opaque `clientSession` for the native SDK. On a network retry, the same idempotency key must recover the same partner request/session; never create a second charge. The current mock adapter immediately records an obviously simulated success; it must never be enabled in production. The partner's approved phone SDK handles contactless/PIN entry. Do not send card numbers, CVV, PIN, or raw NFC data through this API or app bridge.

The backend is an integration-ready MVP scaffold, not yet a live payment product. Before live use, the selected partner must confirm onboarding/KYC ownership, merchant approval, settlement and dispute responsibilities, SoftPOS/PCI MPoC scope, production webhook behavior, security review, privacy/data retention, account recovery, and operational support. Production also requires deployment secrets, TLS, backups, monitoring, rate limits and partner certification. No funds are handled by this service.

## Container deployment

Build from the repository root with `docker build -f backend/tap-to-pay/Dockerfile -t tapdesk-api .`. Supply `DATABASE_URL`, a random `JWT_SECRET`, `PAYMENT_PROVIDER` and the partner's secrets from the deployment secret manager. The image intentionally exits in production until a non-mock licensed-partner adapter is implemented.
