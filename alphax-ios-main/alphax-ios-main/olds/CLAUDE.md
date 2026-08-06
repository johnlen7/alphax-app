# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**AlphaX** is an iOS/iPadOS/tvOS media streaming app built with SwiftUI. It connects to an AlphaX auth API to obtain media server credentials, then uses the server API to stream live TV, movies, and series.

- **Minimum deployment:** iOS 15, iPadOS 15, tvOS 15
- **Xcode 15+, Swift 5.9+** required
- No CocoaPods or SPM external dependencies — pure native Swift

## Build & Test

All builds go through Xcode. There is no CLI build script.

- **Build/Run:** `Cmd+R` in Xcode, target `ONBRPlayer`
- **Run tests:** `Cmd+U` in Xcode, target `ONBRPlayerTests`
- **Test files:** `APIClientTests.swift`, `ParentalControlTests.swift`, `StreamPlayerTests.swift` (XCTest)
- No SwiftLint or other linter configured

## Architecture

**MVVM with SwiftUI.** Feature modules live under `Features/`, each containing a `*View.swift` and a `*ViewModel.swift`.

### Auth Flow

1. `LoginView` / `AuthViewModel` — calls `AlphaXApiClient` (`POST /api/login`) with an account code.
2. Returns media server credentials (server URL, username, password) stored in Keychain via `KeychainHelper`.
3. `AlphaXApp` restores credentials on launch and injects `AuthViewModel` as an `@EnvironmentObject`.

### Navigation

After login, `HomeView` shows a grid menu. Each destination slides in as an overlay panel — there is no `NavigationStack` wrapping the app. Views push/pop by toggling state in parent views.

### API Clients

| File | Purpose |
|------|---------|
| `Core/Network/APIClient.swift` | Media server API — categories, streams, EPG, series info |
| `Core/Network/ONBRApiClient.swift` | AlphaX login API (`AlphaXApiClient`) |
| `Core/Network/ONBRCatalogAPI.swift` | AlphaX catalog API — favorites, continue watching (`AlphaXCatalogAPI`) |
| `Core/Network/MediaServerModels.swift` | Codable models for all server API responses |

### Player

`Core/Player/StreamPlayer.swift` builds stream URLs from server credentials. Playback uses `AVKit.VideoPlayer` wrapped in `AVPlayerViewControllerRepresentable`. Stream format (HLS/TS) and quality are user preferences stored in `@AppStorage`.

### Design System

All spacing, colors, and typography live in `DesignSystem/`. Use `AlphaXColors` (`alphaX*` tokens), `AlphaXTypography` (`alphaX*` fonts), and `AlphaXSpacing` constants rather than hard-coded values. `AdaptiveLayout` provides device-class-aware sizing (phone / pad / tv).

**Color palette:** Vibrant purple (#8B2FD9) for ambient/chrome, gold (#FFB800) for CTAs/interactive elements.

### State Management Conventions

- `@StateObject` for ViewModels owned by a view
- `@EnvironmentObject` for app-wide singletons (`AuthViewModel`, `NetworkMonitor`)
- `@AppStorage` for persisted user preferences
- `NetworkMonitor.shared` detects connectivity and shows an offline banner

### Localization

All user-facing strings must use `String(localized:)`. String tables are in `Localization/` for `en`, `pt-BR`, and `es`.

### Security

- Credentials (username, password, activation code) are stored only in Keychain — never in UserDefaults.
- ATS (`NSAllowsArbitraryLoads = true`) is intentionally set in `Info.plist` to support HTTP stream URLs from user-configured servers. Prefer HTTPS when constructing URLs.
- Parental control PIN is hashed before storage (`ParentalControl.swift`).

## Known Issues

Key items from the project audit to be aware of:
- Video player missing a close/back button in fullscreen mode
- Search input fields in `MoviesView`/`SeriesView` are not yet wired up
- Episode sorting in `DetailViewModel` has a type-mismatch bug
- Stream URL user/password encoding uses unsafe character set
- Several views do not surface error messages to the user
