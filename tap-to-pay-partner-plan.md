# Nigeria Tap to Pay: bank-partner MVP plan

## Product direction

Build an English-language merchant app for Nigerian small businesses and sole traders. The first product uses a participating bank/acquirer or authorised payment provider for merchant acceptance, settlement and the approved phone-based Tap to Pay technology. The app brand in the current concept is **TapDesk** (working name).

The current interface is a product demo: transactions in demo mode are simulated, and the app does not read NFC or move money. Do not reuse Netto's code, logo, screenshots, wording, or protected brand assets.

## Partnership model

- **Our company:** owns the product concept, brand, merchant app, software, product roadmap and customer experience, subject to the commercial agreement.
- **Bank/acquirer or authorised provider:** confirms its permitted partner model; contracts with and approves merchants; performs KYC/underwriting; provides acquiring, authorisation, clearing, settlement, dispute handling and approved payment acceptance technology.
- **SoftPOS provider:** supplies the partner-approved phone SDK and device/security monitoring, either directly or through the bank/acquirer.
- **Our backend:** handles merchant-facing app accounts, transaction views, secure partner API orchestration, signed webhook processing, refund requests, payout display, reconciliation views, support history and audit logs. It does not hold or settle merchant funds.

CBN publishes payment-provider licence categories and provider lists. The exact permissions and any registration/agency requirements depend on the real operating arrangement; get the chosen institution's compliance team and Nigerian payments counsel to approve the model before live transactions. The bank/acquirer should confirm the applicable CBN rules and ownership of each regulated activity in writing.

## MVP app features

1. Merchant registration and sign-in; business name, contact details and partner onboarding status.
2. Payment amount entry in NGN and partner-enabled Tap to Pay on the devices approved by that partner.
3. Clear payment outcomes: processing, success, decline, reversal, refund and unknown status.
4. Transaction history, search/filter, receipt details, and refund requests for authorised staff.
5. Partner-supplied payout/settlement status and reconciliation history.
6. Merchant owner, manager and cashier roles; device registration and audit history.
7. Support and service status screens.

## Explicitly out of scope for the first pilot

Our own acquiring or switching operations, custody of merchant funds, a proprietary card reader, raw card/PIN/NFC capture, lending, wallets, cross-border payments, inventory and loyalty. Add only after the partner, legal, compliance and business case support it.

## Current build

- English merchant dashboard with NGN amount entry and clearly labelled local demo mode.
- Separate Flutter merchant-app shell with secure token storage, API-backed activity/payout screens, refund requests, and a provider-neutral native payment bridge.
- Separate TypeScript/Fastify API and PostgreSQL schema, independent of the ZITA reading backend.
- Merchant registration/sign-in, merchant-scoped transaction history, refund and payout APIs, audit records, idempotency keys and signed webhook contract.
- Mock payment adapter for local product walkthroughs; production startup fails closed until an actual partner adapter replaces it. Payment retries retain an idempotency key and the app waits for partner-confirmed status.
- No live payment API or native SoftPOS SDK has been connected because the partner's integration contract and approved SDK are not yet available.

## Build and partnership sequence

1. Confirm initial merchant segment, pilot geography, Android/iPhone support and target volume.
2. Approach Nigerian banks/acquirers and CBN-authorised payment providers with the demo, backend outline and partner questions below.
3. Select an institution and confirm in writing who handles merchant contracts, KYC, acquiring, settlement, disputes, customer complaints, data protection and security incidents.
4. Receive sandbox access, SDK, supported-device list, API/webhook specifications, reconciliation files and certification requirements.
5. Implement the provider adapter and native Android/iOS SDK integration; verify payment state transitions, retries, reversals, refunds, webhooks, receipts and reconciliation in sandbox.
6. Complete the institution's technical/security review, PCI MPoC validation scope, regulatory/compliance sign-off, production operations and controlled merchant pilot.

## Questions for a prospective partner

- Can your institution sponsor or provide a co-branded Tap to Pay product for Nigerian micro-merchants?
- Which regulated entity signs merchant agreements and performs KYC, underwriting and ongoing reviews?
- Which exact CBN licence/approval covers each party's role in this proposed operating model?
- Which approved SoftPOS SDK and PCI MPoC listing applies? Which Android/iOS versions and phone models are supported?
- Does the SDK support contactless cards and mobile wallets? Does the design require PIN-on-glass, and how is that approved and secured?
- Do you provide a sandbox, merchant onboarding API, session/payment APIs, signed webhooks, refund APIs and payout/reconciliation feeds?
- Who is the source of truth for payment status, merchant fees, settlement timing, reversals, chargebacks and refunds?
- What are the security audit, incident response, data retention, hosting, support, certification and service-level requirements?
- What commercial model, minimum volume, fees, exclusivity, support duties, IP ownership and termination/migration rights apply?

## Pitch framing

> We are building an English-language mobile acceptance product for Nigerian small businesses that want to take contactless payments using a compatible phone. We bring the product, software and merchant experience. We are seeking an authorised institution to provide merchant approval, acquiring, settlement and its approved SoftPOS technology. We propose a limited partner-controlled pilot with clear responsibilities and measurable merchant outcomes.

## Reference material

- [CBN Payment Service Providers](https://www.cbn.gov.ng/PaymentsSystem/PSPs.html)
- [CBN Guidelines on Operations of Electronic Payment Channels in Nigeria](https://www.cbn.gov.ng/out/2020/ccd/reviewed%20and%20approved%20guidelines%20on%20operations%20of%20electronic%20payment%20channels%20in%20nigeria%202020.pdf)
- [CBN Payments System Supervision](https://www.cbn.gov.ng/PaymentsSystem/index.html)
- [PCI SSC Mobile Payments on COTS (MPoC)](https://www.pcisecuritystandards.org/standards/mobile-payments-on-cots-mpoc/)
- [PCI validated MPoC software list](https://listings.pcisecuritystandards.org/assessors_and_solutions/mpoc_software?agree=true&reference=2024-01457.001)
