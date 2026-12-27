import 'package:flutter_test/flutter_test.dart';

import 'package:local_store/main.dart';

void main() {
  test('Note 与 Map 双向往返不丢字段', () {
    final Note note = Note(
      id: 3,
      title: '买书',
      body: '《Flutter实战》第 11 章',
      pinned: true,
      updatedAt: DateTime(2026, 12, 27, 10, 30),
    );
    final Note back = Note.fromMap(note.toMap());
    expect(back.id, 3);
    expect(back.title, '买书');
    expect(back.body, '《Flutter实战》第 11 章');
    expect(back.pinned, isTrue);
    expect(back.updatedAt.year, 2026);
  });
}
