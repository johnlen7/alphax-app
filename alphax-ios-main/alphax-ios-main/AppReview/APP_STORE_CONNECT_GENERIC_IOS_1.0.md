# App Store Connect - Generic Template (iOS 1.0)

Objetivo: preencher os campos de metadados e App Review com texto claro e consistente para o AlphaX Player.

Este arquivo nao garante aprovacao. Ele organiza o baseline recomendado para submissao.

## Basic release data

- Platform: iOS
- Version: `1.0`
- Product page language: `English (U.S.)`
- App type: BYOC media player utility (no hosted catalog)

## App Store metadata (copy/paste base)

### App name

`AlphaX Player`

### Subtitle

`BYOC Media Player`

### Promotional text (max 170)

```text
Neutral BYOC media player for your own playlists. No hosted content catalog, no provider marketplace, and no account required to test the demo UI.
```

### Description (max 4000)

```text
AlphaX Player is a general-purpose media player utility built on a BYOC (Bring Your Own Content) model.

The app does not host, distribute, recommend, or sell third-party content. Users can connect their own media sources, such as direct server credentials or M3U playlist URLs.

Key capabilities:
- Demo mode available without account
- Connect your own media source
- Browse channels, movies, and series from user-provided sources
- Native iOS playback experience
- Local favorites and continue-watching
- Local parental-control features

Important:
- No proprietary hosted media catalog
- No built-in third-party provider marketplace
- No default third-party branded catalog
- App Review can validate the UI without login
```

### Keywords (max 100)

```text
media player,video player,m3u,xtream,playlist,byoc,avplayer,iptv,stream player
```

### Support URL

`<SUPPORT_URL>`

### Marketing URL

`<MARKETING_URL>`

### Copyright (max 200)

```text
Copyright (c) 2026 AlphaX Player. All rights reserved.
```

## Screenshots and previews

### General rules

- Use real screenshots from the app.
- Avoid third-party logos/posters in default demo views.
- Keep first screenshots focused on core utility value.

### Suggested sequence (iPhone 6.9")

1. Home/Browse in demo mode
2. Playlist configuration screen (neutral wording)
3. Player screen with permitted sample media

## Build and compliance

### Build

- Confirm `CFBundleShortVersionString = 1.0`
- Confirm `MARKETING_VERSION = 1.0`
- Validate app launch + navigation + playback on device/simulator

### Export compliance

Suggested base statement:

```text
This app uses only standard Apple-provided encryption (HTTPS/TLS via iOS frameworks) and does not implement proprietary encryption algorithms.
```

## App Review Notes (base)

```text
Hello App Review Team,

Thank you for reviewing AlphaX Player.

AlphaX Player is a neutral BYOC media player utility. The app does not host, distribute, or sell third-party content.

Review flow:
1) Open app
2) Browse demo UI without account
3) Optionally test user-provided source connection via server credentials or M3U URL

Login required: No (demo mode available)

Review contact:
- Name: <REVIEW_CONTACT_NAME>
- Email: <REVIEW_CONTACT_EMAIL>
- Phone: <REVIEW_CONTACT_PHONE>

Support URL: <SUPPORT_URL>
Privacy Policy: https://johnlen7.github.io/alphax-privacy/

Best regards,
<RESPONSIBLE_PERSON_NAME>
```

## Final pre-submit checks

- [ ] Version/build values match `1.0`
- [ ] Support and privacy URLs are public and accessible
- [ ] No misleading content claims in metadata
- [ ] Screenshots are from the real app and policy-safe
