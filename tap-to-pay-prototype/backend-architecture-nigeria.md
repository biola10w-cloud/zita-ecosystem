# Nigeria Tap to Pay backend plan

## Current state

The TapDesk screen in `index.html` is an English/NGN merchant UI. Its **Explore the demo** mode stores simulated activity in page memory and does not read NFC or move money. A separate Flutter client is scaffolded under `mobile/`, and an independent API and PostgreSQL schema sit under `backend/tap-to-pay`; the API has merchant auth, payment/refund/payout endpoints, audit records, idempotency, webhook verification, a local-only mock provider and a production fail-closed guard. The mobile app communicates with a generic method-channel bridge; no bank SDK is assumed. ZITA's existing backend belongs to a separate reading product and should not be reused for payment processing. The current code is an integration-ready MVP scaffold, not a certified/live payment service.

## Recommended operating model

Build the merchant product and its backend, then connect it to a Nigerian bank/acquirer or appropriately authorised payment partner. The partner should own the regulated payment rails: merchant underwriting approval, card acceptance/acquiring, authorisation, clearing, settlement, chargebacks and the certified phone acceptance SDK. Our backend coordinates the app and partner, keeps the merchant-facing records, and reports the partner's authoritative statuses. It must not hold or settle merchant funds.

CBN publishes licence categories and a current list of Payment Service Providers, and its payment-channel guidance describes distinct acquirer and terminal-provider roles. The exact licensing/agency perimeter depends on the commercial and technical model, so have the partner's compliance team and Nigerian payments counsel approve it before live transactions. See [CBN Payment Service Providers](https://www.cbn.gov.ng/PaymentsSystem/PSPs.html), [CBN payment-channel guidance](https://www.cbn.gov.ng/out/2020/ccd/reviewed%20and%20approved%20guidelines%20on%20operations%20of%20electronic%20payment%20channels%20in%20nigeria%202020.pdf), and [CBN licence categories](https://www.cbn.gov.ng/out/2020/ccd/categorization%20of%20psps.pdf).

For phone-based card acceptance, require the partner to identify its approved, supported solution and provide its SDK and integration requirements. PCI SSC's MPoC program covers payment acceptance on commercial off-the-shelf phones, including contactless acceptance and PIN entry. Do not build your own card reader or PIN capture. See [PCI MPoC](https://www.pcisecuritystandards.org/standards/mobile-payments-on-cots-mpoc/) and the [PCI validated MPoC software list](https://listings.pcisecuritystandards.org/assessors_and_solutions/mpoc_software?agree=true&reference=2024-01457.001).

## Backend responsibilities

- Merchant account, staff access, device registration and onboarding status. The partner remains authoritative for KYC approval and acquiring eligibility.
- A provider adapter that calls the partner's APIs and SDK-facing services. Keep provider-specific code behind this adapter so a future partner change does not rewrite the app.
- Payment session creation and status tracking. The sensitive card-present interaction stays in the partner's approved SDK; the app sends only the partner's payment reference and safe transaction metadata to our API.
- A signed webhook endpoint that verifies each partner notification, deduplicates retries, and advances a payment through an explicit state machine: `created`, `processing`, `succeeded`, `declined`, `reversed`, `refund_pending`, `refunded`, or `unknown`.
- Transaction history, receipt data, refund requests, dispute/support handoff, payout status and reconciliation reports, all based on partner-confirmed events.
- Audit trail, role-based access, rate limits, alerting, operational dashboards and a support view.

## Data and payment security boundaries

- Never send PAN, CVV, PIN, magnetic-stripe data, or raw NFC/card data through our API, logs, analytics or database.
- Do not store card credentials. Store the partner's opaque payment reference, amount in kobo, currency (`NGN`), timestamps, outcome, merchant ID and receipt-safe display details only.
- Keep partner secrets in a managed secret store, separate sandbox and production credentials, rotate keys, and restrict access by service and environment.
- Verify webhook signatures, use idempotency keys on payment/refund actions, and make webhook processing safe to replay.
- Require TLS, short-lived access tokens, multi-factor authentication for administrator access, least-privilege roles, encrypted backups and an auditable support workflow.
- Agree data-controller/processor roles, retention, breach handling, cross-border hosting and privacy notices with the partner and qualified Nigerian counsel before launch.

## Suggested first deployment

Use a small TypeScript API service, PostgreSQL, a background worker for webhook/reconciliation jobs, and object storage only if receipts or exports require it. Keep the mobile app, API and provider adapter independently deployable. Start in the partner's sandbox. Choose cloud region and hosting only after the partner's security requirements and applicable Nigerian data-protection obligations are confirmed.

### Initial API surface

| Route | Purpose |
| --- | --- |
| `POST /v1/auth/session` | Start or refresh a merchant staff session |
| `GET /v1/merchant` | Return the signed-in merchant profile and onboarding status |
| `POST /v1/payments` | Create a partner payment session with amount in kobo and an idempotency key |
| `GET /v1/payments/{id}` | Return the latest partner-confirmed payment state |
| `GET /v1/payments` | Paginated transaction history and filters |
| `POST /v1/payments/{id}/refunds` | Request a partner-authorised refund |
| `GET /v1/payouts` | Show partner-reported settlement and payout records |
| `POST /v1/webhooks/{provider}` | Receive and verify partner events; no user authentication, signature required |

The mobile app should treat webhook-driven status as final. A client timeout must show "Checking payment" and query status; it must never assume a payment failed or succeeded based only on the phone response.

## Decisions needed from the bank/acquirer before integration

1. Which legal entity signs the merchant agreement and completes KYC?
2. Do they provide SoftPOS on Android, iPhone, or both, and what exact PCI MPoC solution/listing and supported-device policy applies?
3. Do they offer sandbox credentials, payment/refund APIs, signed webhooks, test cards and reconciliation/payout APIs?
4. Who is the system of record for payment state, fees, refunds, disputes and settlement timing?
5. What uptime, incident notification, support, audit, data retention and hosting requirements do they impose?
6. What business role may our company perform, and does it require CBN authorisation, registration, or operate under the partner's approved arrangement?

## Build sequence

1. Keep the current browser demo clearly marked as simulated and convert the interface to English/NGN as a separate front-end task.
2. Get written partner answers to the decisions above; don't implement a guessed payment API or choose a SoftPOS SDK yet.
3. Build merchant authentication, profile, transaction state model, audit events and a fake provider adapter against a sandbox-only environment.
4. Integrate the partner's sandbox SDK/API and validate retries, webhook replay, reversals, refunds, reconciliation and device compatibility.
5. Complete partner certification, security review and compliance approval before enabling production credentials.
