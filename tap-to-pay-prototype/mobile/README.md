# TapDesk mobile client

This is a separate Flutter merchant app shell. It uses English and NGN, talks to the TapDesk API, stores its short-lived bearer token in secure storage, and isolates phone payment acceptance behind a `MethodChannel`. There is no bank SDK in this project yet.

## Flutter platform setup

Android and iOS wrappers are generated for this app. The Android application ID is `ng.tapdesk.tapdesk_merchant`; the iOS bundle ID is `ng.tapdesk.tapdeskMerchant`. Resolve packages from this directory with:

```powershell
flutter pub get
```

Wrappers were generated with Flutter 3.50.2. The SDK used for that setup was temporary and is not included in this repository; install Flutter 3.50 or newer to continue local development. Android compilation also needs the Android SDK. iOS compilation needs macOS and Xcode. No payment SDK is included. The app treats a missing native payment bridge as unavailable, and safe placeholder handlers are provided under `platform-bridge-templates/`.

Use the API URL for your backend when running on a device. Android emulators can use `http://10.0.2.2:4100`; iOS simulators can use `http://127.0.0.1:4100`. For any non-local build, use an HTTPS API endpoint:

```powershell
flutter run --dart-define=API_BASE_URL=https://your-api.example
```

The browser demo is still available at `../index.html`.

## Payment acceptance contract

The app-facing native bridge is `ng.tapdesk/payment_acceptance` in `lib/services/tap_to_pay_bridge.dart`:

- `isAvailable` returns whether the financial institution's approved SDK is initialized and usable on this device.
- `startPayment` receives our payment ID, amount in kobo, `NGN`, and the partner's opaque `clientSession` returned by `POST /v1/payments`.
- The native SDK reports its local result to the Dart caller. The app does not treat that local result as final; it waits for the API's partner-confirmed payment state.
- The native SDK/provider must keep card number, PIN, CVV and raw NFC data inside its approved SDK. Never add those values to channel arguments, app logs, crash reports, or our API.

The institution's team can implement this channel natively or provide a Flutter plugin. Once selected, the integration maps only the partner's approved session fields and callbacks to this contract. The backend adapter must allowlist the `clientSession` fields and verify final status by signed partner webhook or a server-to-server status check.

## Current behavior

- Merchant registration/sign-in, transaction/payout loading and refund request screens are wired to the separate API.
- Explore Demo creates in-memory simulated payments only.
- Live collection stays unavailable unless the merchant is approved, the API returns a partner session, and the native approved SDK reports itself available.
- No partner SDK, acquiring credentials, settlement rails, production key, or card data processing is included.
