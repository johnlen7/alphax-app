# ONBR Player

App iOS/iPadOS/tvOS para streaming de mídia.

## Requisitos

- Xcode 15+
- iOS 15+ / iPadOS 15+
- Swift 5.9+

## Estrutura

- **App** — `ONBRPlayerApp.swift` (entrada e navegação)
- **Core** — Rede (APIClient, MediaServerModels), Keychain, StreamPlayer
- **DesignSystem** — Cores, tipografia, espaçamento
- **Components** — Botão, campo, card, sidebar, poster
- **Features** — Auth, Home, Live TV, Movies, Series, Account, Settings, Details, Player
- **Localization** — en, pt-BR, es
- **Resources** — Assets (logo, login-bg), Info.plist

## Como abrir e rodar

1. Abra **LiveCineApp/ONBRPlayer.xcodeproj** no Xcode.
2. Selecione o target **ONBRPlayer** e um simulador (iPhone ou iPad).
3. Build & Run (⌘R).

## API

- **Login (ONBR API):** POST /api/login com `codigo`, `usuario`, `senha`.
  - Resposta: `success`, `token`, `user`, `server` (url, username, password do servidor de mídia).
- Após o login, o app usa as credenciais retornadas em `server` para acessar o servidor de mídia (categorias, listas, EPG, etc.).
- Credenciais são salvas no Keychain.

## Assets

- **Logo:** `Resources/Assets.xcassets/Images/logo_onbr.imageset` (usar `logo_onbr trans.png`).
- **Login background:** gradiente local em `Features/Auth/LoginView.swift` (sem fetch remoto de imagem).
- **Login branding seguro:** `ONBRUseBrandedLoginLogo=false` no `Info.plist` por padrão (usa cabeçalho neutro local).

## App Review (5.2.3)

- Templates e checklist de evidências: pasta `AppReview/`.
- Checklist de layout iPad (Guideline 4): `AppReview/IPAD_LAYOUT_CHECKLIST.md`.
- Antes de submeter, validar `AppReview/SUBMISSION_GATE.md`.

## tvOS

O projeto está configurado apenas para iOS. Para tvOS, adicione um target tvOS no Xcode e inclua os mesmos arquivos; use `#if os(tvOS)` onde o layout for específico para TV.
