# Ativação AlphaX Com Login E 1 Aparelho

## Resumo
- Sim, dá pra fazer no painel atual.
- Base escolhida: fluxo AlphaX atual (`activate.php` + `api/alphax/*`).
- Regra nova: MAC só ativa depois de validar `código DNS + usuário + senha` contra servidor Xtream.
- Se inválido, não cria entitlement/token; app continua pedindo login.
- Se assinatura/cota = `1 tela`, só 1 MAC ativo por cliente. Cliente pode desativar no app e ativar outro aparelho.

## Mudanças Principais
- Alterar ativação pública em `activate.php`:
  - adicionar campos `codigo`, `usuario`, `senha`;
  - validar código em `dns_servers`;
  - chamar `player_api.php?username=...&password=...`;
  - só gravar `alphax_entitlements` se `user_info.auth == 1`;
  - salvar Xtream validado em `alphax_users.preset_xtream_*`.

- Estender schema AlphaX:
  - adicionar `max_devices INTEGER DEFAULT 1` em `alphax_users`;
  - opcional: adicionar `last_validated_at` e `activation_source` em `alphax_entitlements`;
  - migração idempotente em `api/migrate-alphax.php`.

- Aplicar limite 1 tela:
  - antes de ativar novo MAC, contar entitlements ativos do usuário;
  - se limite atingido e MAC diferente, retornar erro claro: “Limite de aparelhos atingido. Desative aparelho antigo no app.”
  - mesmo MAC pode reativar/renovar token.

- Criar endpoint app:
  - `POST /api/alphax/deactivate-device.php`
  - entrada: `mac_address`, `Authorization: Bearer <pair_token>`;
  - valida token + MAC;
  - marca entitlement como `revoked` ou remove vínculo;
  - expira `alphax_pair_codes` daquele MAC;
  - próximo `entitlement.php` do aparelho antigo retorna `expired`.

- Ajustar painel admin `alphax_users.php`:
  - mostrar número de aparelhos ativos por cliente;
  - permitir editar `max_devices`;
  - botão admin “Desativar aparelho” em cliente pareado;
  - manter aprovar/suspender atual.

## Contrato Do App
- App continua chamando `pair-init.php` para registrar MAC/chave.
- Usuário abre `activate.php`, informa:
  - ID/MAC do aparelho;
  - chave do aparelho;
  - código DNS;
  - usuário;
  - senha.
- App faz `pair-poll.php`; só recebe token se credenciais forem válidas e limite permitir.
- Menu do app chama `deactivate-device.php`; depois apaga token local e volta para tela de ativação.

## Testes
- Ativar com código/login/senha válidos: cria usuário/entitlement ativo, app recebe token.
- Login/senha inválidos: não ativa MAC, não cria entitlement ativo.
- Código DNS inválido: bloqueia ativação.
- Mesmo cliente com `max_devices=1`: segundo MAC bloqueado enquanto primeiro ativo.
- Desativar via app: primeiro MAC passa a `expired`; segundo MAC consegue ativar.
- Admin suspende cliente: `entitlement.php` retorna status não ativo.
- Expiração do cliente: app bloqueia em próxima checagem.

## Assumptions
- Fluxo oficial é AlphaX atual, não `/api/login.php` legado.
- Desativação principal fica dentro do app via novo endpoint.
- `1 tela` = `max_devices = 1` por `alphax_users`.
- Validação de login/senha usa Xtream `player_api.php` do DNS cadastrado pelo `codigo`.
