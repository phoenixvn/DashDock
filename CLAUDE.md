# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

DashDock is a macOS menu bar app with WidgetKit desktop widgets for monitoring Google Analytics 4, Google AdSense, and Google Search Console in real-time. It's distributed outside the App Store via Sparkle auto-updater.

## Build & Run

```bash
# Prerequisites: Xcode 15+, xcodegen
brew install xcodegen

# First-time setup
cp Config.xcconfig.example Config.xcconfig
# Edit Config.xcconfig with GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET

# Generate Xcode project from project.yml
xcodegen generate

# Build from CLI (unsigned for local dev)
xcodebuild -project DashDock.xcodeproj -scheme DashDock -configuration Debug build \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO

# Or open in Xcode
open DashDock.xcodeproj
```

```bash
# Unit tests (pure logic; no host app, so they never touch the installed app's defaults/Keychain)
xcodebuild -project DashDock.xcodeproj -scheme DashDockTests test \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
# Single test: add -only-testing:DashDockTests/LicensePolicyTests/testDefinitiveFailureDropsPro
```

`DashDockTests` compiles `DashDockShared/` plus a hand-picked list of app files (see `project.yml`), so code under test must stay free of UI/actor dependencies. Add new files to that list. No linter is configured.

## Architecture

### Targets

- **DashDock** — main menu bar app (`DashDock/` + `DashDockShared/`)
- **DashDockWidgets** — WidgetKit extension (`DashDockWidgets/` + `DashDockShared/`)
- **DashDockWatch** — watchOS 10 skeleton app (placeholder UI only, does not use `DashDockShared/`)
- **DashDockTests** — macOS unit tests (see Build & Run)

The app and widget targets share code via `DashDockShared/` (not a framework — sources are compiled into each target directly).

### Data Flow

```
Google APIs (GA4 Data/Admin, AdSense Management)
    ↓ URLSession + Bearer token
APIClient (generic GET/POST, error parsing, token injection)
    ↓
GA4Client / AdSenseClient (per-API rate limiter: 10 req/min)
    ↓
DataSyncManager (polling: GA4 realtime user-set, min 30s Pro / 120s Free; reports 5m; AdSense 5m)
    ↓ writes to
SharedDataStore (JSON files in ~/Library/Application Support/DashDock, fixed keys)
    ↓ reads from
Widget TimelineProvider (15-min refresh) + MenuBarPopover UI
```

### Auth Flow

OAuth 2.0 + PKCE via `GoogleAuthManager`:
1. Starts local `NWListener` on a random port
2. Opens system browser to Google consent
3. Receives callback on local HTTP server
4. Exchanges code for tokens → saves to Keychain (per account ID)
5. Fetches user info → creates `GoogleAccount`

Tokens are persisted in Keychain, scoped by account ID. Session restore on launch reads `SharedDataStore.currentAccount` then checks for a matching Keychain entry.

### State Management

All `@Observable` (macOS 14+), no Combine:
- `GoogleAuthManager` — auth state, current account
- `DataSyncManager` — polling, cached data in memory
- `AppState` — tab selection, setup flow flag
- `SubscriptionManager` — freemium tier backed by Polar license keys (key + activation ID in Keychain, service `com.bami.dashdock.polar`). Owns the tier limits: free = 120s min realtime refresh and `systemSmall` widget only; pro = 30s and more widget sizes. `DataSyncManager` applies the refresh minimum via `RefreshPolicy` and restarts polling on `.dashDockTierDidChange`. `maxProperties` is declared but has nothing to enforce yet (each `GoogleAccount` holds one property)
- License failures go through `LicensePolicy`: transient errors (offline, Polar 5xx/429) keep Pro for 14 days after the last successful check; definitive ones (revoked, wrong benefit, 4xx) drop to Free. A new key (typed or from `dashdock://activate`) is stored only after Polar accepts it, so a bad key never replaces a working license

### Multi-Account Model

- `GoogleAccount` stores per-account config: `ga4PropertyID`, `adSenseAccountID`, etc.
- Accounts list persisted in `SharedDataStore.accounts` (UserDefaults)
- Current account in `SharedDataStore.currentAccount`
- Tokens scoped by account ID in Keychain
- Change the current account only through `GoogleAuthManager.switchAccount(to:)` / `updateCurrentAccount(_:)`; `MenuBarPopover` observes `currentAccount?.id` to show setup or start syncing
- `signOut()` removes only the current account (token + list entry) and falls back to another signed-in account; tier and preferences are kept. Token refresh signs out only on `invalid_grant`, not when offline
- Metric caches use fixed keys but record an owner (`account|property|adsense`); `DataSyncManager.configure` calls `SharedDataStore.claimMetricCaches(for:)`, which wipes them when the owner differs

### Widget Architecture

Widgets only read from `SharedDataStore` (no API calls). The main app calls `WidgetCenter.shared.reloadAllTimelines()` after each sync. Widget data reflects whichever account was last synced.

No App Group is used (sideloaded build, sandbox off), and `UserDefaults.standard` is per-bundle-ID, so the widget can't see the app's defaults. Everything the widget reads is therefore a JSON file in `~/Library/Application Support/DashDock/`: metric caches (`ga4_realtime.json`, …) and `shared_state.json` (tier + currency, also read by `WidgetTier.current()`). Account config stays in UserDefaults. This assumes the widget extension runs unsandboxed (releases are built with `CODE_SIGNING_ALLOWED=NO`, so no entitlements are applied), which has not been verified on a real install. If the widget is sandboxed (signed builds, App Store), that path resolves inside its container and an App Group is required.

## Key Conventions

- **No third-party deps** except Sparkle 2.6.4 (auto-update)
- Build config via `Config.xcconfig` (gitignored) → Info.plist: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `SPARKLE_ED_PUBLIC_KEY`, `POLAR_CHECKOUT_URL`, `POLAR_ORGANIZATION_ID`, `POLAR_BENEFIT_ID`. `PolarConfig` treats empty or unexpanded `$(...)` values as missing
- `LSUIElement = true` — menu bar only, no Dock icon
- App sandbox disabled (required for local OAuth HTTP server)
- Project generated from `project.yml` via XcodeGen — edit `project.yml` not the `.xcodeproj` directly
- Number formatting utilities in `DashDockShared/NumberFormatting.swift`: `.formattedCompact()`, `.formattedCurrency()`, `.formattedPercent()`

## Release Process

```bash
# Generate EdDSA keys (one-time)
./scripts/release.sh generate-keys

# Build release DMG
./scripts/release.sh build <version>
```

`build` sets the version and a new `CFBundleVersion` in the app, widget and watch Info.plists (commit that change). The build number is one more than the highest of: Info.plist, any `sparkle:version` in `appcast.xml` / `deploy/dashdock/appcast.xml` / `releases/appcast-entry-*.xml` (gitignored, local only), and a hard floor of 6 (`SHIPPED_FLOOR`). This matters because Sparkle compares build numbers and v1.1.2 shipped as build 6 before the version was reset to 1.0.0. It then runs `xcodegen`, builds an unsigned universal (arm64 + x86_64) Release, packages a DMG into `releases/`, and signs it with Sparkle EdDSA. Feed at `appcast.xml`.

### Hosting (`deploy/`)

Releases are served from Cloudflare Pages project `dashdock-releases`. A Worker (`deploy/worker/`) proxies `realitech.dev/dashdock/*` so Sparkle's `SUFeedURL` (`https://realitech.dev/dashdock/appcast.xml`) stays stable. Copy `appcast.xml` and the DMG into `deploy/dashdock/`, then run `wrangler pages deploy dashdock --project-name=dashdock-releases --branch=main` (see `deploy/README.md`).

## Polar Billing

License activation flow:
1. User clicks "Upgrade" in Settings → Billing → opens `POLAR_CHECKOUT_URL` in browser
2. After purchase, Polar redirects to a success URL containing the license key
3. App handles `dashdock://activate?key=<license_key>` to auto-activate
4. Manual fallback: user pastes the key into Settings → Billing → Activate

Configure the Polar checkout product's **Success URL** to:
```
dashdock://activate?key={license_key}
```

The URL scheme is registered in `DashDock/Resources/Info.plist` under `CFBundleURLTypes` and handled by a `kAEGetURL` Apple Event handler in `AppDelegate` (not `.onOpenURL`, which only fires while a SwiftUI window is open).

## Development Status

Completed: GA4 MVP, comparative analytics (sparklines/trends), AdSense integration.
Planned: notifications/alerts, Search Console, Claude AI insights, multi-account improvements, App Store.
