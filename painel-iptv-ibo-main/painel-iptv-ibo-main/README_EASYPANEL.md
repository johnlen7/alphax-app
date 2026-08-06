# Deploy no EasyPanel

## 1) Subir projeto
- Envie esta pasta para um repositório Git ou suba o `.zip` extraído no serviço.
- No EasyPanel, crie um novo app usando `Dockerfile`.

## 2) Build/Run
- Build context: raiz desta pasta.
- Dockerfile: `Dockerfile`
- Porta interna: `80`

## 3) Domínios
Configure os dois domínios no mesmo app:
- `https://alphabrrevenda.top`
- `https://painel-ios.alphabrrevenda.top`

O app iOS já aponta para `painel-ios.alphabrrevenda.top`, então esse host deve servir o mesmo container e o mesmo volume do painel principal.

## 4) Volumes persistentes
Configure os volumes:
- `/var/www/html/api`
- `/var/www/html/img/logo`
- `/var/www/html/img_custom`
- `/var/www/html/splashscreen`
- `/var/www/html/uploads`

## 5) Inicialização automática do banco
O container executa automaticamente:
- `php /var/www/html/scripts/init_db.php`

Esse bootstrap cria/atualiza as tabelas essenciais, incluindo:
- `api/.ansdb.db`
- `api/.anspanel.db`
- `api/.alphaxdb.db`
- `api/.payment_links.db`
- `api/.adb.db`
- `api/.logs.db`
- `api/.db.db`
- `api/intro.db`
- `api/sport.db`
- `api/smartsport.db`
- `api/catch.db`
- `api/db/studiolivecode_qrcode.db`
- `api/db/.db_ads.db`
- `api/.eggziedb.db`

## 6) Endpoints iOS
Depois do deploy, confirme:
- `https://painel-ios.alphabrrevenda.top/activate.php`
- `POST https://painel-ios.alphabrrevenda.top/api/alphax/pair-init.php`
- `GET https://painel-ios.alphabrrevenda.top/api/alphax/pair-poll.php?mac_address=...`
- `GET https://painel-ios.alphabrrevenda.top/api/alphax/entitlement.php?mac_address=...`

## 7) Login inicial
- Usuário: `admin`
- Senha: `admin`

Altere após o primeiro acesso.
