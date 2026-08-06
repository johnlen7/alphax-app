# API de Revendedor — AlphaX Panel

Integração para revendedores gerenciarem ativações, créditos e subrevenda de forma programática.

---

## Autenticação

Todas as requisições exigem o header:

```
X-API-Key: sua_chave_aqui
```

### Como obter uma chave API

1. Acesse o painel IBO: `https://painel.alphabrrevenda.top` (substituir pelo seu domínio)
2. Menu: **Gerenciar → Chaves API** (ou similar)
3. Clique em **Gerar Nova Chave**
4. Copie a chave fornecida e guarde em local seguro

### Exemplo de requisição com chave

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/me \
  -H "X-API-Key: seu_token_aqui"
```

---

## URL Base

```
https://painel-ios.alphabrrevenda.top/api/reseller/
```

(Substituir `painel-ios.alphabrrevenda.top` pelo domínio correto em seu ambiente)

---

## Endpoints

| Método | Endpoint                        | Descrição                                   |
|--------|--------------------------------|---------------------------------------------|
| GET    | `/me`                          | Dados do revendedor autenticado             |
| GET    | `/credits`                     | Saldo de créditos                           |
| GET    | `/activations`                 | Listar ativações (com filtros opcionais)    |
| POST   | `/activations`                 | Criar nova ativação                         |
| PATCH  | `/activations_item.php?id=123` | Atualizar ativação                          |
| DELETE | `/activations_item.php?id=123` | Deletar ativação                            |
| GET    | `/dns-servers`                 | Listar servidores DNS disponíveis           |
| GET    | `/health`                      | Validar chave API (ping)                    |
| GET    | `/subresellers`                | Listar subrevenda                           |
| POST   | `/subresellers`                | Criar subrevenda                            |
| POST   | `/credits_purchase.php`        | Comprar créditos                            |

---

## Exemplos cURL

### 1. Validar chave (Health Check)

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/health \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta (sucesso):**
```json
{
  "success": true,
  "message": "API key is valid",
  "reseller_id": 42,
  "reseller_name": "Seu Nome"
}
```

---

### 2. Obter dados pessoais do revendedor

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/me \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta:**
```json
{
  "success": true,
  "data": {
    "id": 42,
    "nome": "Seu Nome",
    "email": "seu@email.com",
    "saldo_creditos": 500,
    "ativo": true
  }
}
```

---

### 3. Verificar saldo de créditos

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/credits \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta:**
```json
{
  "success": true,
  "data": {
    "saldo": 500,
    "moeda": "BRL",
    "valor_unitario": 0.50
  }
}
```

---

### 4. Listar ativações

Sem filtros:
```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/activations \
  -H "X-API-Key: seu_token_aqui"
```

Com filtro de plataforma (Roku):
```bash
curl -X GET "https://painel-ios.alphabrrevenda.top/api/reseller/activations?platform=roku" \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta:**
```json
{
  "success": true,
  "data": [
    {
      "id": 1,
      "plataforma": "roku",
      "mac_address": "AA:BB:CC:DD:EE:FF",
      "usuario": "usuario123",
      "data_criacao": "2026-05-01 14:30:00",
      "data_expiracao": "2026-06-01 14:30:00",
      "status": "ativo"
    }
  ],
  "total": 1
}
```

---

### 5. Criar ativação Roku

```bash
curl -X POST https://painel-ios.alphabrrevenda.top/api/reseller/activations \
  -H "X-API-Key: seu_token_aqui" \
  -H "Content-Type: application/json" \
  -d '{
    "platform": "roku",
    "mac_address": "AA:BB:CC:DD:EE:FF",
    "username": "usuario_teste",
    "password": "senha_teste",
    "dns_codigo": "codigo_dns_opcional",
    "expire_days": 30
  }'
```

**Resposta (sucesso - 201):**
```json
{
  "success": true,
  "message": "Activation created successfully",
  "data": {
    "id": 123,
    "platform": "roku",
    "mac_address": "AA:BB:CC:DD:EE:FF",
    "username": "usuario_teste",
    "created_at": "2026-05-06 10:00:00",
    "expires_at": "2026-06-05 10:00:00"
  }
}
```

---

### 6. Criar ativação iOS

```bash
curl -X POST https://painel-ios.alphabrrevenda.top/api/reseller/activations \
  -H "X-API-Key: seu_token_aqui" \
  -H "Content-Type: application/json" \
  -d '{
    "platform": "ios",
    "username": "usuario_ios",
    "password": "senha_ios",
    "expire_days": 30
  }'
```

**Resposta (sucesso - 201):**
```json
{
  "success": true,
  "message": "Activation created successfully",
  "data": {
    "id": 124,
    "platform": "ios",
    "username": "usuario_ios",
    "created_at": "2026-05-06 10:05:00",
    "expires_at": "2026-06-05 10:05:00"
  }
}
```

---

### 7. Atualizar ativação

```bash
curl -X PATCH https://painel-ios.alphabrrevenda.top/api/reseller/activations_item.php?id=123 \
  -H "X-API-Key: seu_token_aqui" \
  -H "Content-Type: application/json" \
  -d '{
    "username": "novo_usuario",
    "password": "nova_senha",
    "expire_days": 60
  }'
```

**Resposta (sucesso - 200):**
```json
{
  "success": true,
  "message": "Activation updated successfully"
}
```

---

### 8. Deletar ativação

```bash
curl -X DELETE https://painel-ios.alphabrrevenda.top/api/reseller/activations_item.php?id=123 \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta (sucesso - 204):**
```
(sem body)
```

---

### 9. Listar servidores DNS

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/dns-servers \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta:**
```json
{
  "success": true,
  "data": [
    {
      "id": 1,
      "codigo": "DNS001",
      "nome": "Servidor DNS Principal",
      "ip": "8.8.8.8",
      "ativo": true
    }
  ]
}
```

---

### 10. Listar subrevenda

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/subresellers \
  -H "X-API-Key: seu_token_aqui"
```

**Resposta:**
```json
{
  "success": true,
  "data": [
    {
      "id": 100,
      "nome": "Subrevenda A",
      "email": "subA@email.com",
      "saldo": 250,
      "ativo": true
    }
  ]
}
```

---

### 11. Criar subrevenda

```bash
curl -X POST https://painel-ios.alphabrrevenda.top/api/reseller/subresellers \
  -H "X-API-Key: seu_token_aqui" \
  -H "Content-Type: application/json" \
  -d '{
    "nome": "Nova Subrevenda",
    "email": "sub@email.com",
    "saldo_inicial": 100
  }'
```

**Resposta (sucesso - 201):**
```json
{
  "success": true,
  "message": "Subreseller created successfully",
  "data": {
    "id": 101,
    "nome": "Nova Subrevenda",
    "email": "sub@email.com",
    "saldo": 100
  }
}
```

---

### 12. Comprar créditos

```bash
curl -X POST https://painel-ios.alphabrrevenda.top/api/reseller/credits_purchase.php \
  -H "X-API-Key: seu_token_aqui" \
  -H "Content-Type: application/json" \
  -d '{
    "quantidade": 100,
    "metodo_pagamento": "cartao_credito"
  }'
```

**Resposta (sucesso - 201):**
```json
{
  "success": true,
  "message": "Purchase initiated",
  "data": {
    "pedido_id": "PED-2026-001",
    "quantidade": 100,
    "valor_total": 50.00,
    "status": "pendente"
  }
}
```

---

## Formatos de Resposta

### Sucesso

```json
{
  "success": true,
  "data": { ... },
  "message": "Operação bem-sucedida"
}
```

### Erro

```json
{
  "success": false,
  "error": "invalid_key",
  "message": "API key inválida ou expirada"
}
```

---

## Códigos HTTP

| Código | Significado                                |
|--------|---------------------------------------------|
| 200    | OK — requisição bem-sucedida               |
| 201    | Created — recurso criado com sucesso       |
| 204    | No Content — deletado com sucesso          |
| 400    | Bad Request — dados inválidos              |
| 401    | Unauthorized — chave API inválida/faltando |
| 403    | Forbidden — sem permissão para recurso     |
| 404    | Not Found — recurso não encontrado         |
| 405    | Method Not Allowed — método HTTP inválido  |
| 409    | Conflict — violação de regra de negócio   |
| 500    | Server Error — erro interno do servidor    |

---

## Plataformas Suportadas

Ao criar ativações, use um dos seguintes valores para `platform`:

- `roku` — Roku TV
- `ios` — Apple iPhone/iPad
- `mac` — Apple Mac/MacBook
- `android` — Android phone/tablet
- `firestick` — Amazon Fire TV Stick
- `webos` — LG WebOS TV
- `tizen` — Samsung Tizen TV

---

## Exemplo Completo de Integração

Workflow prático em 5 passos:

### 1. Gerar/validar chave API

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/health \
  -H "X-API-Key: sua_chave_aqui"
```

### 2. Verificar saldo de créditos

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/credits \
  -H "X-API-Key: sua_chave_aqui"
```

Se saldo < 1 crédito, compre antes de continuar:

```bash
curl -X POST https://painel-ios.alfabrrevenda.top/api/reseller/credits_purchase.php \
  -H "X-API-Key: sua_chave_aqui" \
  -H "Content-Type: application/json" \
  -d '{"quantidade": 50, "metodo_pagamento": "cartao_credito"}'
```

### 3. Criar ativação Roku

```bash
curl -X POST https://painel-ios.alphabrrevenda.top/api/reseller/activations \
  -H "X-API-Key: sua_chave_aqui" \
  -H "Content-Type: application/json" \
  -d '{
    "platform": "roku",
    "mac_address": "AA:BB:CC:DD:EE:FF",
    "username": "cliente_novo",
    "password": "senha_segura_123",
    "expire_days": 30
  }'
```

Anote o ID retornado (ex: `id: 123`)

### 4. Listar ativações para confirmar

```bash
curl -X GET "https://painel-ios.alphabrrevenda.top/api/reseller/activations?platform=roku" \
  -H "X-API-Key: sua_chave_aqui"
```

### 5. Verificar novo saldo

```bash
curl -X GET https://painel-ios.alphabrrevenda.top/api/reseller/credits \
  -H "X-API-Key: sua_chave_aqui"
```

O saldo deve ter decrementado em 1 crédito.

---

## Suporte e Documentação Adicional

- **Email**: suporte@alphabrrevenda.top
- **Painel Admin**: https://painel.alphabrrevenda.top
- **Status da API**: https://painel-ios.alphabrrevenda.top/api/reseller/health

---

## Changelog

### v1.0 — 2026-05-06
- Lançamento inicial da API de revendedor
- Endpoints de ativação (CRUD)
- Gerenciamento de créditos
- Suporte para subrevenda
