# Rebrand ONBR Player → AlphaX

## Context

The app is currently branded as "ONBR Player" throughout — colors, logos, class names, string literals, and assets all carry the `ONBR` prefix. The goal is a complete visual rebrand to **AlphaX**, using the color palette extracted from the AlphaX logo (vibrant purple + gold/amber "X" + deep purple).

---

## New AlphaX Color Palette (extracted from logo)

| Token | Current ONBR | New AlphaX | Notes |
|---|---|---|---|
| `alphaXAccent` | `#7C3AED` | `#8B2FD9` | Vibrant purple from logo text |
| `alphaXGold` (**NEW**) | — | `#FFB800` | Gold from the "X" — CTAs, highlights |
| `alphaXGoldGlow` (**NEW**) | — | `#FF8C00` | Orange edge glow on "X" — hover/glow effects |
| `alphaXBgDark` | `#151025` | `#0F0A1E` | Slightly deeper for contrast |
| `alphaXBgMid` | `#1F1A30` | `#1A1430` | Minimal shift |
| `alphaXCard` | `#7C3AED@75%` | `#8B2FD9@70%` | Matched to new accent |
| `alphaXCardHover` | `#8C46FF@85%` | `#9B40FF@85%` | Brighter hover |
| `alphaXCardBorder` | `#B464FF@30%` | `#B464FF@30%` | Keep — works well |
| `alphaXLoginGrad1` | `#7C3AED` | `#8B2FD9` | Primary gradient start |
| `alphaXLoginGrad2` | `#6D28D9` | `#5B1FA0` | Deep purple from logo |
| `alphaXSelectGrad` | `#4C1D95` | `#5B1FA0` | Deep purple |
| `alphaXListItemBg` | `#1E1B35` | `#1C1830` | Minimal shift |
| `alphaXGrad1` | `#251238` | `#1A0D2E` | Deeper purple |
| `alphaXGrad2` | `#4A2568` | `#3D1D5E` | Logo purple tones |
| `alphaXGrad3` | `#254A8A` | `#2A3D7A` | Slightly muted blue |
| `alphaXGrad4` | `#1A5C4A` | `#1A4D52` | Teal shift (less green) |
| AccentColor asset | `#0091EB` | `#8B2FD9` | Fix the mismatch |
| Launch bg asset | `#151025` | `#0F0A1E` | Match new bgDark |

### Gold usage strategy

Gold (`#FFB800`) replaces purple in interactive/action elements:
- Primary CTA buttons (ONBRButton gradient)
- Selected tab indicator (ONBRTabBar capsule)
- Focus rings on tvOS (FocusModifiers)
- Text field focus border
- Progress bars on PosterCard

Purple remains the ambient/chrome color (backgrounds, cards, gradients).

---

## Phase 1: Design System Foundation (4 files)

Update color values and add new gold tokens. Keep old `onbr*` names as deprecated typealiases so nothing breaks during transition.

### 1.1 — `DesignSystem/ONBRColors.swift` → rename to `AlphaXColors.swift`
- Replace all `onbr*` static properties with `alphaX*` using new hex values
- Add new: `alphaXGold`, `alphaXGoldGlow`
- Add deprecated typealiases: `static var onbrAccent: Color { alphaXAccent }` etc.

### 1.2 — `DesignSystem/ONBRTypography.swift` → rename to `AlphaXTypography.swift`
- Rename `ONBRTypographyDevice` → `AlphaXTypographyDevice`
- Rename `onbrH1`→`alphaXH1`, `onbrH2`→`alphaXH2`, `onbrH3`→`alphaXH3`, `onbrBody`→`alphaXBody`, `onbrBodyBold`→`alphaXBodyBold`, `onbrCaption`→`alphaXCaption`
- Add deprecated typealiases

### 1.3 — `DesignSystem/ONBRSpacing.swift` → rename to `AlphaXSpacing.swift`
- Rename `ONBRSpacing` → `AlphaXSpacing`
- Add `typealias ONBRSpacing = AlphaXSpacing`

### 1.4 — `DesignSystem/FocusModifiers.swift`
- Change `Color.onbrAccent` → `Color.alphaXGold` (focus rings)
- Rename `onbrFocusableCard()` → `alphaXFocusableCard()`

**✅ Checkpoint:** Build for iOS + tvOS simulators

---

## Phase 2: Components (7 files)

### 2.1 — `Components/ONBRButton.swift` → `AlphaXButton.swift`
- Rename struct `ONBRButton` → `AlphaXButton`
- **Visual change:** Replace purple gradient with gold gradient: `alphaXGold` → `alphaXGoldGlow`
- Shadow: `alphaXGold.opacity(0.45)` instead of `alphaXAccent`
- Update font/spacing refs to `alphaX*`

### 2.2 — `Components/ONBRCard.swift` → `AlphaXCard.swift`
- Rename struct, update all internal color refs

### 2.3 — `Components/ONBRTextField.swift` → `AlphaXTextField.swift`
- Rename struct
- Focus ring: `alphaXGold` instead of `alphaXAccent`

### 2.4 — `Components/ONBRTabBar.swift` → `AlphaXTabBar.swift`
- Rename struct
- Selected capsule: gold gradient
- Update `Image("logo_onbr")` → `Image("logo_alphax")` (3 occurrences)

### 2.5 — `Components/ONBRAsyncImage.swift` → `AlphaXAsyncImage.swift`
- Rename: `ONBRAsyncImage`, `ONBRImageType`, `ONBRImagePlaceholder`, `ONBRImageURLSanitizer`, `ONBRImageCacheController`

### 2.6 — `Components/PosterCard.swift`
- Update color refs. Progress bar: `alphaXGold`

### 2.7 — `Components/CategorySidebar.swift`
- Replace 3 hardcoded RGB values (lines 57-58, 63) with design system tokens:
  - Selected: `[Color.alphaXLoginGrad2, Color.alphaXSelectGrad]`
  - Unselected: `[Color.alphaXListItemBg.opacity(0.5), Color.alphaXListItemBg.opacity(0.3)]`
  - Border: `Color.alphaXListItemBg`
- Update `ONBRSpacing` → `AlphaXSpacing`, font refs
- Rename `onbrFocusableCard()` → `alphaXFocusableCard()`

**✅ Checkpoint:** Build + visually verify buttons, cards, tab bar, text fields

---

## Phase 3: Network/Core Renames (7 files)

Non-visual but necessary for consistency.

### 3.1 — `Core/Network/ONBRApiClient.swift` → `AlphaXApiClient.swift`
- Rename 10+ structs/enums: `ONBRApiConfig`→`AlphaXApiConfig`, `ONBRLoginRequest`→`AlphaXLoginRequest`, `ONBRLoginResponse`→`AlphaXLoginResponse`, `ONBRUser`→`AlphaXUser`, `ONBRConfig`→`AlphaXConfig`, `ONBRServer`→`AlphaXServer`, `ONBRApiClient`→`AlphaXApiClient`, `ONBRServerValidationResponse`→`AlphaXServerValidationResponse`, `ONBRApiError`→`AlphaXApiError`
- **⚠️ DO NOT change:** `baseURL` value `"https://api.onbrplayer.top"`, demo URL

### 3.2 — `Core/Network/ONBRCatalogAPI.swift` → `AlphaXCatalogAPI.swift`
- Rename all `ONBR*` structs/enums/classes

### 3.3 — `Core/Storage/KeychainHelper.swift`
- Rename enum case names (`onbrUsername`→`alphaXUsername` etc.)
- **⚠️ KEEP raw string values** (`"onbr_username"`, `"onbr_password"`, `"onbr_token"`) to preserve existing user data

### 3.4 — `Core/Logging/AppLogger.swift` — Update comments only
### 3.5 — `Core/Player/StreamPlayer.swift` — Update comments/refs
### 3.6 — `Core/Player/MKVRemuxProxyLoader.swift` — Update comments/refs
### 3.7 — `Core/Network/APIClient.swift` + `MediaServerModels.swift` — Update refs to renamed types

**✅ Checkpoint:** Build + test login flow end-to-end

---

## Phase 4: App Entry + All Feature Views (25+ files)

Mechanical find-and-replace across all files.

### Global replacements table:

| Find | Replace |
|---|---|
| `ONBRSpacing` | `AlphaXSpacing` |
| `.onbrH1` | `.alphaXH1` |
| `.onbrH2` | `.alphaXH2` |
| `.onbrH3` | `.alphaXH3` |
| `.onbrBody` | `.alphaXBody` |
| `.onbrBodyBold` | `.alphaXBodyBold` |
| `.onbrCaption` | `.alphaXCaption` |
| `Color.onbrBgDark` | `Color.alphaXBgDark` |
| `Color.onbrBgMid` | `Color.alphaXBgMid` |
| `Color.onbrAccent` | `Color.alphaXAccent` |
| `Color.onbrLoginGrad1` | `Color.alphaXLoginGrad1` |
| `Color.onbrLoginGrad2` | `Color.alphaXLoginGrad2` |
| `Color.onbrSelectGrad` | `Color.alphaXSelectGrad` |
| `Color.onbrListItemBg` | `Color.alphaXListItemBg` |
| `Color.onbrCardBorder` | `Color.alphaXCardBorder` |
| `Color.onbrCard` | `Color.alphaXCard` |
| `ONBRButton(` | `AlphaXButton(` |
| `ONBRCard(` | `AlphaXCard(` |
| `ONBRTextField(` | `AlphaXTextField(` |
| `ONBRTabBar(` | `AlphaXTabBar(` |
| `ONBRAsyncImage(` | `AlphaXAsyncImage(` |
| `ONBRImageCacheController` | `AlphaXImageCacheController` |
| `ONBRImageType` | `AlphaXImageType` |
| `ONBRImagePlaceholder` | `AlphaXImagePlaceholder` |
| `ONBRImageURLSanitizer` | `AlphaXImageURLSanitizer` |
| `.onbrFocusableCard()` | `.alphaXFocusableCard()` |
| `Image("logo_onbr")` | `Image("logo_alphax")` |
| `Image("launch_logo_onbr")` | `Image("launch_logo_alphax")` |

### 4.1 — `App/ONBRPlayerApp.swift` → `AlphaXApp.swift`
- Rename `ONBRPlayerApp` → `AlphaXApp`, `ONBRAppDelegate` → `AlphaXAppDelegate`
- Apply all global replacements
- Handle `PlayerTypePreference.onbr` migration (keep checking for old raw value `"onbr"`)

### 4.2 — All 24 Feature view files:
- `Features/Auth/LoginView.swift`
- `Features/Auth/DisclaimerView.swift`
- `Features/Auth/DemoDisclaimerView.swift`
- `Features/Auth/AuthViewModel.swift`
- `Features/Home/HomeView.swift`
- `Features/LiveTV/LiveTVView.swift`
- `Features/LiveTV/ChannelListView.swift`
- `Features/Movies/MoviesView.swift`
- `Features/Movies/MoviesViewModel.swift`
- `Features/Series/SeriesView.swift`
- `Features/Series/SeriesViewModel.swift`
- `Features/Search/SearchView.swift`
- `Features/Search/SearchViewModel.swift`
- `Features/Player/VideoPlayerView.swift`
- `Features/Player/PlayerViewModel.swift`
- `Features/Player/PlayerSettingsSheet.swift`
- `Features/Details/DetailView.swift`
- `Features/Details/DetailViewModel.swift`
- `Features/Favorites/FavoritesView.swift`
- `Features/ContinueWatching/ContinueWatchingView.swift`
- `Features/Settings/SettingsView.swift`
- `Features/Settings/ParentalControlView.swift`
- `Features/Account/AccountView.swift`
- `Features/Activation/ActivationRequiredView.swift`

### 4.3 — Test files (3):
- `ONBRPlayerTests/APIClientTests.swift`
- `ONBRPlayerTests/ParentalControlTests.swift`
- `ONBRPlayerTests/StreamPlayerTests.swift`
- Update `@testable import` and all ONBR type references

**✅ Checkpoint:** Build all targets + walk through every screen

---

## Phase 5: Assets & Resources

### 5.1 — Image assets
- `Assets.xcassets/Images/logo_onbr.imageset/` → rename to `logo_alphax.imageset`, replace PNG with AlphaX logo
- `Assets.xcassets/launch_logo_onbr.imageset/` → rename to `launch_logo_alphax.imageset`, replace PNG
- Replace `AppIcon.appiconset/` PNGs with AlphaX icons
- Update `Contents.json` in each imageset with new filenames

### 5.2 — Color assets
- `Assets.xcassets/AccentColor.colorset/Contents.json` — change from `#0091EB` to `#8B2FD9`
- `Assets.xcassets/onbrLaunchBgDark.colorset/` → rename to `alphaXLaunchBgDark.colorset`, update color value

### 5.3 — Info.plist (iOS)
- `CFBundleDisplayName`: `"ONBR Player"` → `"AlphaX"`
- `UILaunchScreen/UIColorName`: `"onbrLaunchBgDark"` → `"alphaXLaunchBgDark"`
- `UILaunchScreen/UIImageName`: `"launch_logo_onbr"` → `"launch_logo_alphax"`
- Remove `ONBRUseBrandedLoginLogo` key
- Update `NSPrivacyPolicyURL` if new domain exists

### 5.4 — Info-tvOS.plist — Same changes as iOS

### 5.5 — Localization (3 files)
- `en.lproj/Localizable.strings`: Replace "ONBR Player" → "AlphaX"
- `pt-BR.lproj/Localizable.strings`: Replace "ONBR Player" / "O ONBR Player" → "AlphaX" / "O AlphaX"
- `es.lproj/Localizable.strings`: Replace "ONBR Player" → "AlphaX"

**✅ Checkpoint:** Verify launch screen, app icon, all logo images, localized disclaimer text

---

## Phase 6: Xcode Project

### 6.1 — Rename project file: `ONBRPlayer.xcodeproj` → `AlphaXPlayer.xcodeproj`
### 6.2 — Update `project.pbxproj`:
- Target names: `ONBRPlayer` → `AlphaXPlayer`, `ONBRPlayerTV` → `AlphaXPlayerTV`
- Scheme names: Update in `xcshareddata/xcschemes/`
- File references for renamed .swift files
- **⚠️ Keep** `PRODUCT_BUNDLE_IDENTIFIER` as `br.com.onbr.player` (if app already published)
### 6.3 — Rename test directory: `ONBRPlayerTests/` → `AlphaXPlayerTests/`

---

## Phase 7: Cleanup

- Remove all deprecated typealiases from Phase 1
- Final global search for `onbr` (case-insensitive) — should only match API URLs and Keychain raw values
- Update `CLAUDE.md` to reference AlphaX instead of ONBR
- Clean build from scratch (`Cmd+Shift+K` then `Cmd+B`)
- Run all unit tests (`Cmd+U`)

---

## ⚠️ DO NOT Change (data/API preservation)

| Item | Value | Reason |
|---|---|---|
| API base URL | `https://api.onbrplayer.top` | Server address |
| Demo URL | `https://servidor-demo.onbrplayer.top` | Server address |
| Keychain service | `"br.com.onbr.player"` | Loses stored credentials |
| Keychain key raw values | `"onbr_username"`, `"onbr_password"`, `"onbr_token"` | Loses stored data |
| UserDefaults key | `"br.com.onbr.player.installed"` | Triggers false fresh install |
| Bundle identifier | `br.com.onbr.player` | Creates new App Store listing |

---

## Verification Checklist

- [ ] **Visual:** Walk through all screens — Login, Disclaimer, Home, Live TV, Movies, Series, Search, Favorites, Continue Watching, Account, Settings, Parental Control, Detail, Player
- [ ] **Functional:** Login flow (all 4 modes), playback, favorites, EPG
- [ ] **Assets:** App icon, launch screen, all logo images show AlphaX
- [ ] **Localization:** Disclaimer text says "AlphaX" in en/pt-BR/es
- [ ] **Regression:** Global search for `onbr` excluding API URLs and Keychain raw values = zero results
- [ ] **Platforms:** Test on iPhone, iPad, Apple TV simulators
- [ ] **Gold accent:** Buttons, selected tabs, focus rings, progress bars all use gold (#FFB800)
- [ ] **Purple ambient:** Backgrounds, cards, gradients use new purple tones
