# Login Só Para Operadores Do Painel

## Resumo
- `login.php` vira login do painel, não login/ativação de cliente.
- Aceita só:
  - admin: `ADMIN = 1`;
  - revendedor: `ADMIN = 0`, `store_type = 1`;
  - subrevendedor: `ADMIN = 0`, `store_type = 2`.
- Cliente final/ativação AlphaX fica fora disso. `activate.php`, `pair-init.php`, `pair-poll.php`, `entitlement.php` continuam sendo fluxo de ativação.

## Mudanças Chave
- Ajustar `api/app-login.php`:
  - remover cadastro automático de usuário final;
  - remover login por `server_code`;
  - autenticar só por `USERNAME + PASSWORD`;
  - bloquear `store_type = 0` com erro claro: `Acesso permitido apenas para admin, revendedor ou subrevendedor`;
  - retornar `type`: `admin`, `reseller`, ou `subreseller`;
  - criar sessão com `id`, `admin`, `store_type`, `username`, `name`.
- Ajustar `login.php`:
  - remover campo `Servidor`;
  - manter só `Usuário` e `Senha`;
  - redirecionar admin para `/admin_home.php`;
  - redirecionar revendedor/subrevendedor para `/users.php`.
- Ajustar `admin.php`:
  - pode continuar existindo como atalho visual de admin;
  - se usar mesmo endpoint, só aceita `type === admin`;
  - link “voltar para usuário” vira “voltar para login do painel” ou remove, para não parecer ativação.

## Fora Do Escopo
- Não mexer em ativação AlphaX.
- Não exigir Xtream `codigo + usuario + senha` em `activate.php`.
- Não criar `alphax_users` por login de painel.
- Não alterar regra de 1 aparelho/token.

## Testes
- Admin válido entra e vai para `/admin_home.php`.
- Revendedor válido entra e vai para `/users.php`.
- Subrevendedor válido entra e vai para `/users.php`.
- Usuário final `store_type = 0` não entra no painel.
- Credencial errada retorna erro e não cria sessão.
- `activate.php` continua abrindo sem sessão e fluxo AlphaX segue separado.

## Assumptions
- Revendedor = `ADMIN = 0`, `store_type = 1`.
- Subrevendedor = `ADMIN = 0`, `store_type = 2`.
- Cliente final/app = `store_type = 0`, nunca deve usar tela de login do painel.
