# Tideline

<img src="doc/images/tideline-banner.svg" alt="Tideline, motor de sincronização offline-first para Dart puro" width="100%">

Motor de sincronização offline-first para Dart puro.

[Read in English](README.md)

## Por quê

Um app que funciona offline precisa registrar cada mudança localmente, enviá-la depois,
sobreviver a entregas duplicadas e decidir o que fazer quando dois aparelhos editam o
mesmo registro. O Tideline quer ser o motor disso, sem depender do Flutter nem de um banco
ou servidor específico:

- uma outbox de mutações imutáveis, cada uma com uma chave de idempotência;
- relógios lógicos híbridos, para que mudanças de aparelhos diferentes tenham uma ordem
  estável;
- resolução de conflitos plugável;
- armazenamento e transporte atrás de interfaces pequenas, com os adapters em pacotes
  próprios.

## Estado

Disponível hoje:

- `Hlc`, `HlcClock` e `Clock`: carimbos de um relógio lógico híbrido que nunca andam para
  trás.
- `Mutation`, `MutationOp` e `MutationStatus`: a entrada da outbox, com um ciclo de vida
  `sealed` de cinco estados.
- `SyncState`: o cursor, o último carimbo e o `nodeId` que um aparelho guarda entre
  execuções.
- `EntityCodec<T>`: o contrato que converte os seus próprios tipos de e para mapas.
- `IdGenerator` e `UuidV7IdGenerator`: cria os ids das mutações como UUID v7, com relógio
  e fonte de aleatoriedade injetáveis.
- `Outbox`, `RecordStore` e `LocalStore`: onde um aparelho guarda a fila de mutações, o
  estado de sync e os registros atuais.
- `InMemoryLocalStore`: uma implementação de referência que guarda tudo na memória.

Planejado, nesta ordem:

1. O ciclo de sincronização (push, pull, retry), testado contra um transporte falso.
1. Resolução de conflitos last-write-wins e tombstones.
1. Um simulador de rede para testes: latência, quedas, duplicatas e troca de ordem.
1. Documentação e exemplos.

## Conceitos

### Relógio lógico híbrido

Um `Hlc` junta uma leitura do relógio de parede em milissegundos, um contador lógico e um
`nodeId`. Ele mantém a ordem causal mesmo quando o relógio de um aparelho para ou volta no
tempo. A forma em texto ordena como uma string comum:

```text
0000018c5f2a-0003-device_7
```

São 12 dígitos hexadecimais de tempo, 4 de contador e o `nodeId`.

### Mutation

Uma `Mutation` é o registro imutável de uma mudança local. O `id` dela é gerado no cliente
e funciona como chave de idempotência, então um servidor pode ignorar com segurança uma
mutação que já processou. O status passa por uma máquina de estados pequena:

```text
Pending -> InFlight -> Acked
                    -> Rejected    (o servidor recusou de vez)
                    -> Failed      (falha técnica, pode voltar à fila)
                    -> Pending     (retry, com mais uma tentativa)
```

`Acked` e `Rejected` são finais. Qualquer outro movimento lança um `StateError`. O
`attempts` conta os envios que terminaram sem sucesso, então uma primeira falha deixa
`Failed(1)`.

### Outbox e armazenamento local

A outbox é a fila de mutações esperando para serem enviadas. Ela fica atrás de duas
interfaces pequenas:

- `Outbox` guarda a fila e o estado de sync. Ela nunca mexe nos seus registros.
- `RecordStore` guarda o registro atual de cada entidade, como mapas.
- `LocalStore` junta as duas e acrescenta o `applyLocal`, que grava o registro e enfileira
  a mutação dele num passo atômico.

Um app com banco de dados tipado próprio implementa só a `Outbox` e chama `enqueue` dentro
da mesma transação que grava os dados. Um app sem banco pode usar o `InMemoryLocalStore`.
Enfileirar a mesma mutação duas vezes não faz nada, e um id de mutação reutilizado com
outro conteúdo lança um `StateError`.

## Uso

```dart
import 'package:tideline/tideline.dart';

void main() {
  final clock = HlcClock(nodeId: 'device_7', clock: const SystemClock());

  final mutation = Mutation.upsert(
    id: '018f3b7e-1c2d-7a4b-8c9d-0123456789ab',
    entity: 'task',
    entityId: 't1',
    payload: {'title': 'Buy milk', 'done': false},
    hlc: clock.send(),
  );

  final acked = mutation.markInFlight().markAcked();

  final label = switch (acked.status) {
    MutationPending() => 'waiting in the outbox',
    MutationInFlight() => 'being sent',
    MutationAcked() => 'accepted by the server',
    MutationRejected(:final reason) => 'refused: $reason',
    MutationFailed(:final attempts) => 'failed after $attempts attempts',
  };

  print(label); // accepted by the server
  print(mutation.toJson()); // a forma enviada ao servidor
}
```

O status é uma classe `sealed`, então o `switch` não precisa de `default` e o compilador
avisa se faltar um caso.

Para manter o dado e a fila juntos, use um `LocalStore`:

```dart
import 'package:tideline/tideline.dart';

Future<void> main() async {
  final hlcClock = HlcClock(nodeId: 'device_7', clock: const SystemClock());
  final ids = UuidV7IdGenerator(clock: const SystemClock());
  final store = InMemoryLocalStore(nodeId: 'device_7');

  await store.applyLocal(
    Mutation.upsert(
      id: ids.next(),
      entity: 'task',
      entityId: 't1',
      payload: {'title': 'Buy milk'},
      hlc: hlcClock.send(),
    ),
  );

  print(await store.recordOf('task', 't1')); // {title: Buy milk}

  final batch = await store.claimPending(limit: 50);
  print(batch.length); // 1

  await store.markAcked([for (final m in batch) m.id]);
  final stored = await store.mutationOf(batch.first.id);
  print(stored!.status is MutationAcked); // true
}
```

O `claimPending` devolve primeiro as mutações pendentes mais antigas e as marca como em
voo, então dois ciclos de sync nunca enviam a mesma.

## Requisitos

Dart 3.14 ou mais novo.

## Notas de design

- Dart puro, com `collection` e `uuid` como únicas dependências de execução até agora.
- Os ids das mutações são UUIDs em minúsculas, então um UUID é sempre uma chave de
  idempotência.
- Os valores são imutáveis. Toda mudança de estado devolve um objeto novo.
- Os erros seguem a causa: `ArgumentError` ou `RangeError` para erro de quem programa,
  `FormatException` para texto não confiável, `StateError` para um movimento que a máquina
  de estados não permite e uma `HlcException` selada para condições que o chamador pode
  recuperar.
- O código é escrito começando pelos testes.

## Desenvolvimento

```bash
dart pub get
dart format .
dart test
dart analyze
```

## Licença

MIT. Veja [LICENSE](LICENSE).
