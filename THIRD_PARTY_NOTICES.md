# Third-party notices

This project is MIT-licensed. Protocol facts were studied from public reverse engineering; the implementation is written independently and does not copy code from GPL/AGPL or unlicensed projects.

- **maibms** (MIT) — Yanyang BMS protocol facts (FC03 register blocks, B-generation layout).
- **Cockpit / DataVision** (MIT) — Lingbo AA55 framing and realtime frame facts.
- **NinebotDash** (GPL-3.0) — protocol facts only (Lingbo FFC0 AT+BOND password flow, Yanyang register subsets); no code copied or derived.
- **NiuHelper** (no license) — protocol documentation only; no code copied.
- **ZEEHO App 3.0.6 interface notes** (lswlc33/zeeho-3d-models PR #2, no license) — protocol facts only: request signing formula, header contract, endpoint paths and response field names. No code copied.
- **Higanoneko/ZEEHO-AutoSign** (no license) and **jixiaotong1999/zeeho-signin** (no license) — protocol facts only: H5/SMART check-in paths, H5 credential extraction approach and idempotency behaviour. No code copied.
- **ZEEHO Scriptable single-account v2.1** (user-supplied local reference, license unknown) — used only to confirm the current app-level signing credentials, the H5 sign-in endpoint/parameter/signature conventions (UUID nonce, `server_name=SMART`, empty-body check-in POST), and cloud field semantics (e.g. `bmssoc` vs `batteryLevel`, online status). No code copied; app-level credentials from this reference are injected into release builds through GitHub Actions secrets and are not committed to this repository.

Runtime dependency note: `flutter_blue_plus` is distributed under the FlutterBluePlus License: free for personal use, nonprofits and educational institutions; commercial use by for-profit organizations or individuals requires a separate commercial license from its author. This project's MIT license does not replace that license.

Other runtime dependencies: `http` (BSD-3-Clause), `crypto` (BSD-3-Clause), `flutter_secure_storage` (BSD-3-Clause), `shared_preferences` (BSD-3-Clause), `workmanager` (MIT). Their licenses apply to those packages themselves.
