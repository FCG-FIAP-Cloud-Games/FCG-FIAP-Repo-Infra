# Eventos da FCG | Proposta v1

As APIs publicam no SNS. Cada consumidor lê a própria fila SQS. O Terraform cria as inscrições, as permissões de entrega e uma fila de erro por destino. A integração das APIs ainda depende dos adaptadores e da validação conjunta do [contrato](https://github.com/gapima/FCG/issues/76).

| API de origem | Tópico SNS | Fila SQS | Consumidor |
|---|---|---|---|
| Users | `user-created` | `notifications-user-created` | Notifications |
| Catalog | `order-placed` | `payments-order-placed` | Payments |
| Payments | `payment-processed` | `catalog-payment-processed` | Catalog |
| Mesma publicação | `payment-processed` | `notifications-payment-processed` | Notifications |

## Testar na máquina local

Use os exemplos como mensagens fictícias nos testes da API. Simule o cliente SNS para capturar `Message` ou coloque o JSON diretamente no `Body` de uma mensagem SQS. As inscrições entregam JSON sem envelope SNS ou MassTransit.

- **Users** publica [UserCreatedEvent](../events/v1/cadastro.json) após o cadastro. Preserve o evento na Outbox até o aceite do SNS.
- **Catalog** publica [OrderPlacedEvent](../events/v1/pedido.json). Ao receber o resultado, confira o pedido e libere o jogo uma única vez se aprovado.
- **Payments** lê o pedido e publica um único PaymentProcessedEvent [aprovado](../events/v1/aprovado.json) ou [recusado](../events/v1/recusado.json). O pedido e a aprovação usam o mesmo `OrderId` e `CorrelationId`. Para a recusa, prepare outro pedido com os IDs do exemplo.
- **Notifications** recebe cadastro e resultado por gatilhos separados. Teste mensagens repetidas e pagamentos recebidos antes do cadastro. A Lambda deste repositório apenas valida o resultado e registra identificadores. Desative a prova antes de ligar a função definitiva à mesma fila.

Use `Version = 1`, `OccurredAt` em UTC e um `EventId` por evento. Uma nova tentativa mantém o ID. O resultado recebe outro ID e preserva a correlação do pedido. Confira moeda e valor numérico em `Price` no pedido e `Amount` no resultado.

**Antes da integração**, passe a saída real de Payments aos consumidores sem editar o JSON. Os exemplos e o leitor de prova usam `EventId` e a versão AWS de Payments consultada usa `eventId`. Confirmem a grafia e se os atributos de mensagem `EventType` e `CorrelationId` enviados pelo cliente de teste serão obrigatórios. Alteração de e-mail ainda não tem rota.

## Configuração na implantação

O responsável pela Infra executa `terraform -chdir=terraform/environments/dev output -json messaging` no workspace correto. Use `region` e os endereços da saída, que já incluem o prefixo do ambiente. Configure os valores em tempo de execução, fora da imagem.

| Serviço | Chave de configuração | Valor em `messaging` |
|---|---|---|
| Users | `AWS__Messaging__UserCreatedTopicArn` | `topics.UserCreatedEvent` |
| Catalog | `AWS__Messaging__OrderPlacedTopicArn` | `topics.OrderPlacedEvent` |
| Catalog | `AWS__Messaging__PaymentProcessedQueueUrl` | `queues["catalog-payment-processed"].url` |
| Payments | `AWS__Messaging__OrderPlacedQueueUrl` | `queues["payments-order-placed"].url` |
| Payments | `AWS__Messaging__PaymentProcessedTopicArn` | `topics.PaymentProcessedEvent` |
| Notifications | Gatilhos SQS da função | `queues["notifications-user-created"].arn` e `queues["notifications-payment-processed"].arn` |

As chaves de Users e Catalog são propostas. Confirme os nomes e os seletores de transporte em cada imagem. Em Payments, confira `AWS__Messaging__Enabled` e `AWS__Messaging__OrderPlacedConsumerEnabled`. Cada serviço precisa de uma identidade autorizada a publicar apenas em seu tópico e consumir suas próprias filas. Confira as [políticas IAM](../terraform/environments/dev/access.tf) e os acessos efetivos da conta.

## Falhas e troca de transporte

- **Entrega.** O aceite do SNS não confirma a chegada em cada fila. Verifique as inscrições e a métrica `NumberOfNotificationsFailed`. Não há fila de erro na inscrição.
- **Consumo.** As filas Standard podem repetir ou inverter mensagens. Registre o par consumidor e `EventId` na mesma transação da alteração de negócio. Remova a mensagem após o sucesso. Renove a visibilidade se o trabalho ultrapassar 30 segundos.
- **Recuperação.** Após cinco recebimentos sem confirmação, verifique a fila `-dlq` da rota. Corrija a causa e reenvie ao destino afetado com o mesmo ID. A retenção é de quatro dias na fila principal e 14 na de erro.
- **Migração.** Teste as novas imagens isoladamente. Pause a publicação, confira a Outbox e drene as filas antigas antes de trocar. Ative um transporte por fluxo e valide cadastro, aprovação, recusa e duplicatas. Se precisar voltar, reconcilie os IDs pendentes antes de retomar o RabbitMQ.
