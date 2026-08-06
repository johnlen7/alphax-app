# Upgrade Seguro do Painel Principal para iOS e Futuro Android

## Resumo

Unificar tudo no painel principal em produção (`https://alphabrrevenda.top`), sem manter um segundo painel iOS separado. O domínio `https://painel-ios.alphabrrevenda.top` deve virar um alias/apontamento para o mesmo app/container/volume do EasyPanel do painel principal, porque o app iOS já chama esse domínio nos endpoints:

- `POST /api/alphax/pair-init.php`
- `GET /api/alphax/pair-poll.php`
- `GET /api/alphax/entitlement.php`
- página pública `/activate.php`

Não deve haver dois bancos separados. O painel principal será o sistema único, e os dois domínios servirão o mesmo código e os mesmos dados.

## Mudanças Principais

- Manter o fluxo Roku atual intacto em `.ansdb.db`, `api/roku_auth.php`, usuários, revendas e créditos existentes.
- Ativar o módulo iOS AlphaX no painel principal usando o código já presente em:
  - `activate.php`
  - `alphax_users.php`
  - `alphax_pair.php`
  - `api/alphax/*`
  - `api/migrate-alphax.php`
- Criar/migrar o banco `api/.alphaxdb.db` em produção sem apagar nenhum `.db` existente.
- Ajustar `.htaccess`/Apache para preservar `Authorization: Bearer <token>`, necessário para `entitlement.php`.
- Atualizar o deploy EasyPanel para manter volumes persistentes:
  - `/var/www/html/api`
  - `/var/www/html/img/logo`
  - `/var/www/html/img_custom`
  - `/var/www/html/splashscreen`
  - opcional: `/var/www/html/uploads`
- Configurar no EasyPanel os dois domínios no mesmo app:
  - `alphabrrevenda.top`
  - `painel-ios.alphabrrevenda.top`
- Não redirecionar os endpoints iOS. O app deve conseguir chamar diretamente `https://painel-ios.alphabrrevenda.top/api/alphax/...`.
- A página `https://alphabrrevenda.top/activate.php` e `https://painel-ios.alphabrrevenda.top/activate.php` devem abrir a mesma tela e gravar no mesmo banco.

## Arquitetura Recomendada

- Fonte principal de ativação Roku e dispositivos legados: `.ansdb.db`.
- Fonte principal de ativação iOS AlphaX: `.alphaxdb.db`.
- Usuários/revendedores/créditos: `.anspanel.db`.
- O painel admin principal enxerga tudo pelo mesmo login.
- iOS fica isolado no namespace `api/alphax/*`, evitando risco de quebrar Roku.
- Android futuro deve entrar como nova plataforma usando o mesmo conceito:
  - se for app com pareamento, criar `api/android/*` ou evoluir para `api/devices/*`;
  - se usar MAC/login estilo Roku, reaproveitar `.ansdb.db`;
  - não misturar Android no fluxo iOS até existir contrato real do app.

## Plano de Implementação

1. Fazer backup antes de qualquer deploy:
   - zip completo do código atual em produção;
   - cópia dos bancos do volume `/var/www/html/api`, principalmente `.ansdb.db`, `.anspanel.db`, `.alphaxdb.db` se já existir.

2. Preparar o código do painel principal:
   - aplicar somente os arquivos necessários do módulo iOS no painel principal;
   - manter `api/roku_auth.php` e telas Roku sem alteração funcional;
   - garantir que `scripts/init_db.php` execute `api/migrate-alphax.php`;
   - garantir que o `docker-entrypoint.sh` copie arquivos PHP/JSON para o volume `api/` sem sobrescrever arquivos `.db`.

3. Corrigir compatibilidade web/API:
   - atualizar `.htaccess` para passar `Authorization` ao PHP;
   - preservar regras antigas de PHP/cPanel apenas se forem necessárias no ambiente;
   - aceitar acesso com `.php`, pois o app iOS atual chama os endpoints com `.php`.

4. Configurar domínios no EasyPanel:
   - adicionar `painel-ios.alphabrrevenda.top` como domínio extra no mesmo serviço do `alphabrrevenda.top`;
   - apontar DNS do subdomínio para o mesmo destino do app principal;
   - emitir HTTPS para ambos;
   - não subir outro app separado para `painel-ios`.

5. Fazer deploy controlado:
   - subir imagem/zip novo no EasyPanel;
   - confirmar que o volume `api` preservou os bancos antigos;
   - confirmar no log que `AlphaX migration complete` rodou sem erro;
   - entrar no admin e verificar menu `AlphaX iOS`.

6. Pós-deploy:
   - cadastrar/confirmar servidores DNS no painel;
   - garantir que cada DNS tenha `codigo`, URL base, status ativo e `owner_user_id` correto;
   - definir se novas ativações iOS serão automáticas ou exigirão aprovação em `alphax_users.php`.

## APIs e Interfaces Públicas

- Continuam funcionando:
  - `POST /api/roku_auth.php`
  - endpoints e telas atuais de Roku/revenda.
- Passam a funcionar no painel principal:
  - `GET /activate.php`
  - `POST /api/alphax/pair-init.php`
  - `GET /api/alphax/pair-poll.php?mac_address=...`
  - `GET /api/alphax/entitlement.php?mac_address=...` com `Authorization: Bearer ...`
- Mesmos endpoints devem funcionar nos dois hosts:
  - `https://alphabrrevenda.top/...`
  - `https://painel-ios.alphabrrevenda.top/...`

## Testes Obrigatórios

- Roku:
  - login por MAC existente continua funcionando;
  - login por código DNS continua funcionando;
  - criação/listagem de usuários não mudou;
  - créditos de revenda continuam corretos.

- iOS:
  - abrir `https://painel-ios.alphabrrevenda.top/activate.php`;
  - chamar `pair-init.php` e receber `pending`;
  - ativar pela página com código DNS, usuário, senha, MAC e chave;
  - `pair-poll.php` retornar `claimed` com token;
  - `entitlement.php` retornar `active` usando Bearer token;
  - suspender/desativar no painel e confirmar que o app recebe `suspended`, `revoked` ou `expired`.

- Domínios:
  - os mesmos testes iOS funcionam em `alphabrrevenda.top` e `painel-ios.alphabrrevenda.top`;
  - o subdomínio `painel-ios` não usa banco separado.

- Persistência:
  - redeploy não apaga `.ansdb.db`, `.anspanel.db` nem `.alphaxdb.db`;
  - usuários e ativações continuam após reiniciar o container.

## Rollback

- Se Roku quebrar, restaurar imediatamente o zip/imagem anterior e manter os bancos do volume.
- Se apenas iOS falhar, remover temporariamente o domínio `painel-ios` do app principal ou ocultar menu iOS, sem tocar no banco Roku.
- Nunca apagar o volume `api` durante rollback.

## Assumptions

- O app iOS não será atualizado agora; por isso `painel-ios.alphabrrevenda.top` precisa continuar existindo.
- A melhor solução é alias de domínio no mesmo EasyPanel, não espelhamento com outro deploy.
- Android fica preparado arquiteturalmente, mas não será implementado até existir o contrato real de endpoints do app Android.
