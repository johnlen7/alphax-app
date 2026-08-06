 URLs finais:

  https://painel-ios.alphabrrevenda.top/activate.php

  Usada para o cliente abrir/copiar a página de ativação.

  POST https://painel-ios.alphabrrevenda.top/api/alphax/pair-init.php

  Envia:

  {
    "mac_address": "02:XX:XX:XX:XX:XX",
    "device_key": "XXXXXXXXXXXX"
  }

  Usada quando abre a tela de entrar/ativar.

  GET https://painel-ios.alphabrrevenda.top/api/alphax/pair-poll.php?mac_address=02:XX:XX:XX:XX:XX

  Consulta a cada 3 segundos por até 10 minutos enquanto espera o painel aprovar/reivindicar o dispositivo. Retorna
  status tipo pending, pending_approval, claimed, expired.

  GET https://painel-ios.alphabrrevenda.top/api/alphax/entitlement.php?mac_address=02:XX:XX:XX:XX:XX
  Authorization: Bearer <pairToken>

  Verifica se ainda está ativo. Retorna active, suspended ou expired, além de features, preset, nome e expiração.

  Código: Core/Network/AlphaXPanelClient.swift:93, Features/Paywall/SignInView.swift:275, Core/Activation/
  ActivationGate.swift:131

  Quando verifica se está ativo
  O app chama entitlement.php:

  na abertura do app
  quando o app volta para foreground/ativo
  quando o usuário toca em "Atualizar ativação" nas configurações