# Terraform · Infraestrutura compartilhada

O primeiro passo de implementação é o [#76](https://github.com/gapima/FCG/issues/76). O grupo vai confirmar os fluxos de eventos, a região, os limites de gasto e como separar os recursos compartilhados dos testes de cada API. Ainda não há recursos para executar com Terraform.

| Caminho previsto | Pergunta que resolve |
|---|---|
| `bootstrap/` | Onde guardar o estado compartilhado e como evitar duas alterações simultâneas? |
| `modules/` | Quais recursos precisam de configuração reutilizável, como uma fila e sua fila de erros? |
| `environments/dev/` | Quais módulos e parâmetros formam o laboratório da equipe? |

Crie as pastas conforme receberem código. Um recurso deve ter um único responsável. Por exemplo, se a infraestrutura compartilhada criar uma fila, o repositório da função receberá o identificador dessa fila para configurar o gatilho.

## O que vai para o Git

- Versionar os arquivos `.tf`, modelos com valores fictícios como `terraform.tfvars.example` e o `.terraform.lock.hcl` de cada projeto raiz. O lock registra as versões dos provedores.
- Manter fora do Git credenciais, `.terraform/`, estados, backups, valores reais em `.tfvars` e planos salvos. Usar a extensão `.tfplan` para os planos. O estado pode conter dados sensíveis.
- O bloqueio do estado compartilhado será definido no #76. Ele protege atualizações simultâneas e tem outra função além do arquivo de versões dos provedores.
