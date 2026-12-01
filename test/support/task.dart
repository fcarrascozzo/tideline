import 'package:tideline/src/entity_codec.dart';

/// A tiny entity used to test the codec contract.
final class Task {
  Task({required this.id, required this.title, this.done = false});

  final String id;
  final String title;
  final bool done;

  @override
  bool operator ==(Object other) =>
      other is Task &&
      other.id == id &&
      other.title == title &&
      other.done == done;

  @override
  int get hashCode => Object.hash(id, title, done);
}

/// A codec for [Task] that follows the contract.
final class TaskCodec implements EntityCodec<Task> {
  const TaskCodec();

  @override
  String get entity => 'task';

  @override
  String idOf(Task value) => value.id;

  @override
  Map<String, Object?> encode(Task value) => {
    'id': value.id,
    'title': value.title,
    'done': value.done,
  };

  @override
  Task decode(Map<String, Object?> map) {
    final id = map['id'];
    final title = map['title'];
    final done = map['done'];

    if (id is! String || title is! String || done is! bool) {
      throw FormatException('Invalid task map', map);
    }

    return Task(id: id, title: title, done: done);
  }
}
