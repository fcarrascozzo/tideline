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
- `Mutation`, `MutationOp`, `MutationStatus` e `MutationStage`: a entrada da outbox, com
  um ciclo de vida `sealed` de cinco estados.
- `SyncState`: o cursor, o último carimbo e o `nodeId` que um aparelho guarda entre
  execuções.
- `EntityCodec<T>`: o contrato que converte os seus próprios tipos de e para mapas.
- `IdGenerator` e `UuidV7IdGenerator`: cria os ids das mutações como UUID v7, com relógio
  e fonte de aleatoriedade injetáveis.
- `Outbox`, `RecordStore` e `LocalStore`: onde um aparelho guarda a fila de mutações, o
  estado de sync e os registros atuais.
- `InMemoryLocalStore`: uma implementação de referência que guarda tudo na memória.
- `RemoteTransport`, `PushResult`, `RemoteChange`, `PullResult` e `TransportException`: a
  única porta que fala com um servidor, e o que ela responde.
- `SyncEngine`: o ciclo de sync. O `pushOnce` envia a fila, o `pullOnce` aplica as
  mudanças remotas, o `syncOnce` faz os dois e o `recoverOrphans` limpa depois de uma
  queda.
- `BackoffPolicy`: quanto esperar depois de envios que falharam.
- `ConflictResolver` e `LastWriterWins`: qual de duas escritas no mesmo registro vence. Os
  deletes ficam guardados como tombstones.

- `package:tideline/testing.dart`: um simulador de rede para testes, com falhas por semente
  e tempo virtual. Veja [Testando com o simulador](#testando-com-o-simulador).

## Instalação

```yaml
dependencies:
  tideline: ^1.0.0
```

Um exemplo completo está em [example/tideline_example.dart](example/tideline_example.dart).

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
- `RecordStore` guarda o registro atual de cada entidade, como mapas, com o carimbo da
  última escrita que aceitou. Um delete deixa um tombstone com o seu carimbo.
- `LocalStore` junta as duas e acrescenta o `applyLocal`, que grava o registro e enfileira
  a mutação dele num passo atômico.

Um app com banco de dados tipado próprio implementa só a `Outbox` e chama `enqueue` dentro
da mesma transação que grava os dados. Um app sem banco pode usar o `InMemoryLocalStore`.
Enfileirar a mesma mutação duas vezes não faz nada, e um id de mutação reutilizado com
outro conteúdo lança um `StateError`.

Para mostrar o estado da fila, pergunte à outbox:

- `counts()` diz quantas mutações há em cada `MutationStage`: `pending`, `inFlight`,
  `acked`, `rejected` e `failed`. Todos os estágios aparecem no mapa, com zero quando não
  há nenhuma.
- `mutationsIn({MutationStage.failed, MutationStage.rejected})` lista as mutações nesses
  estágios, da mais antiga para a mais nova. É a tela de "3 mudanças presas".
- `requeue(id)` devolve uma mutação `Failed` à fila com as tentativas zeradas. É a saída
  para uma que bateu no `maxAttempts`. Uma `Rejected` não volta, porque o servidor
  recusou de vez.
- `discard(id)` remove da fila uma mutação recusada ou falha, por exemplo quando o usuário
  a dispensa. Ele não mexe no registro: a escrita local continua como está.
- `purgeAcked()` remove todas as mutações aceitas e diz quantas foram. O `SyncEngine` faz
  isso sozinho depois de cada push, então a fila só guarda o que ainda está em aberto.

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

### Ciclo de sync

O `SyncEngine` leva os dados entre o seu `LocalStore` e um servidor, por um
`RemoteTransport` que você implementa:

- O `push` envia um lote e responde um resultado por mutação: aceita, recusada de vez, ou
  falha que vale tentar de novo. Uma chamada que falha por inteiro lança uma
  `TransportException`, e o motor marca o lote todo como falha.
- O `pull` devolve uma página de `RemoteChange` e um cursor. O motor segue as páginas até
  o servidor não ter mais nada e salva o cursor depois de cada página.
- Uma mutação que falhou volta para a fila no próximo passe, até chegar a `maxAttempts`
  envios que falharam. O relatório diz quanto esperar, vindo do `BackoffPolicy`. O motor
  nunca agenda nada: o app decide quando chamá-lo.
- Um passe envia no máximo `batchSize` mutações. O `hasMorePending` do relatório diz se a
  fila ainda tem pendentes, e então o app deve chamar de novo na hora. As mutações que
  falharam no passe não são pendentes: voltam no começo do próximo passe, e o
  `retryAfter` diz quando chamar.
- O `rejections` do relatório do push lista as mutações que o servidor recusou de vez, cada
  uma com o motivo. O Tideline não desfaz o registro, porque não guarda a versão anterior.
  Avise o usuário, ou grave um valor corrigido como mutação nova, que tem carimbo mais
  novo e por isso vence. O `discard(id)` tira a recusada da fila.
- O motor remove as mutações aceitas depois de cada push. Passe `purgeAcked: false` para
  mantê-las, por exemplo para auditar o que foi enviado.
- Um pull que lança `HlcException` (`HlcDriftException`) quer dizer que um carimbo do
  servidor está adiantado demais em relação ao relógio do aparelho: o relógio do aparelho
  está errado, ou o servidor emitiu um carimbo no futuro. O cursor não anda, então todo
  pull falha até um dos dois ser corrigido. Nada se perde. Avise o usuário em vez de
  repetir em laço.

### Conflitos

Toda escrita num registro, local ou remota, leva o `Hlc` da sua mutação, e o `RecordStore`
pergunta a um `ConflictResolver` se ela substitui a última escrita que aceitou. O padrão,
`LastWriterWins`, fica com a escrita de maior `Hlc`. Uma escrita com o mesmo `Hlc` não
vence: é a mesma escrita voltando, então repetir não faz mal.

- Uma mudança remota mais velha que uma edição local perde, e uma mais nova vence. A
  mutação local continua na fila de qualquer jeito, porque o servidor ainda precisa
  saber dela.
- Um delete é guardado como tombstone com o seu `Hlc`. Um upsert mais velho que chegue
  depois não traz o registro de volta, e um mais novo traz.
- O `PullReport.applied` conta só as mudanças que o store aceitou.
- Por enquanto os tombstones ficam para sempre. Passe o seu próprio `ConflictResolver` ao
  `InMemoryLocalStore` para mudar a regra.

```dart
import 'package:tideline/tideline.dart';

/// Um transporte que aceita tudo e não tem nada para buscar.
final class DemoTransport implements RemoteTransport {
  @override
  Future<List<PushResult>> push(List<Mutation> batch) async => [
    for (final mutation in batch) PushAccepted(mutation.id),
  ];

  @override
  Future<PullResult> pull({String? cursor, required int limit}) async =>
      PullResult(changes: const [], nextCursor: cursor ?? 'start');
}

Future<void> main() async {
  final clock = HlcClock(nodeId: 'device_7', clock: const SystemClock());
  final ids = UuidV7IdGenerator(clock: const SystemClock());
  final store = InMemoryLocalStore(nodeId: 'device_7');
  final engine = SyncEngine(
    outbox: store,
    records: store,
    clock: clock,
    transport: DemoTransport(),
  );

  await engine.recoverOrphans(); // uma vez, quando o app abre

  await store.applyLocal(
    Mutation.upsert(
      id: ids.next(),
      entity: 'task',
      entityId: 't1',
      payload: {'title': 'Buy milk'},
      hlc: clock.send(),
    ),
  );

  final report = await engine.syncOnce();

  print(report.push.accepted); // 1
  print(report.pull.pages); // 1
  print(report.retryAfter); // 0:00:00.000000
}
```

### Testando com o simulador

O `package:tideline/testing.dart` roda vários aparelhos e um servidor num só processo, numa
rede que quebra as chamadas de propósito. Nada espera de verdade: o tempo é virtual, e toda
escolha aleatória vem de uma semente, então uma execução que falha pode ser repetida.

A rede pode fazer quatro coisas com uma chamada, cada uma com uma chance que você define
num `FaultPlan`:

- `dropRequest`: o servidor nunca vê o pedido.
- `dropResponse`: o servidor aplica o pedido, mas a resposta se perde. É a que exige que o
  id da mutação seja uma chave de idempotência.
- `duplicate`: o servidor recebe o pedido duas vezes.
- `delay`: a chamada falha agora, e o pedido chega ao servidor mais tarde, talvez depois
  de um mais novo.

O `SimulatedServer` aceita cada mutação uma vez, pelo id, e decide qual escrita vence pelo
`Hlc`. Um `SimulatedDevice` é um store, um relógio e um `SyncEngine` ligados à rede. O
`settle` desliga as falhas e sincroniza até nada mais se mover, e o `divergences` lista
cada registro em que um aparelho e o servidor discordam.

```dart
import 'package:tideline/testing.dart';

Future<void> main() async {
  final network = SimulatedNetwork(
    seed: 42,
    plan: FaultPlan(
      dropRequest: 0.2,
      dropResponse: 0.2,
      duplicate: 0.1,
      delay: 0.1,
    ),
  );
  final phone = SimulatedDevice(nodeId: 'phone', network: network);
  final tablet = SimulatedDevice(nodeId: 'tablet', network: network);

  await phone.upsert('task', 't1', {'title': 'Buy milk'});
  await tablet.upsert('task', 't1', {'title': 'Buy oat milk'});
  await phone.sync();
  await tablet.sync();

  await settle(network, [phone, tablet]);

  print(await divergences(network, [phone, tablet])); // []
  print(await phone.store.recordOf('task', 't1')); // {title: Buy oat milk}
}
```

Rode o mesmo cenário em muitas sementes. Quando uma falha, o `divergences` e o `settle`
põem a semente na mensagem, e rodar essa semente de novo repete a falha.

## Requisitos do servidor

O Tideline não traz servidor. O servidor que você escrever precisa seguir algumas regras, e
o `SimulatedServer` de `package:tideline/testing.dart` é uma referência que funciona:

- **Idempotente pelo id da mutação.** O `id` da mutação é a chave de idempotência. Uma
  segunda mutação com um id que o servidor já processou é respondida como aceita, e não é
  aplicada de novo.
- **Um resultado por mutação.** O `push` responde cada mutação do lote com aceita, recusada
  de vez ou falha. Uma mutação sem resposta conta como falha.
- **O `Hlc` decide.** Quando duas escritas tocam o mesmo registro, vence a de maior `Hlc`,
  não importa a ordem em que chegaram. Use a mesma regra dos aparelhos, senão eles não
  convergem. Compare os carimbos com `Hlc.compareTo`, ou como o texto do `Hlc.encode`,
  que ordena igual.
- **Guarde os deletes como tombstones.** Um delete é uma escrita com `Hlc`. Se o servidor o
  esquece, um upsert mais velho que chega tarde traz o registro de volta. Os tombstones
  ficam para sempre por enquanto.
- **Um feed de mudanças com cursor.** O `pull` devolve as mudanças depois de um cursor
  opaco, na ordem em que o servidor as aceitou, e sempre responde com um cursor. Só entra
  no feed a escrita que venceu. O eco das escritas do próprio aparelho é inofensivo.
- **Nunca emita um carimbo no futuro.** Um aparelho recusa a página cujo carimbo está mais
  de um minuto adiantado em relação ao relógio dele, e o pull dele para até isso ser
  corrigido.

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
