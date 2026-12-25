import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/core/api.dart';
import 'package:juriona/models/conversations.dart';

class Pages extends JurionaApi {
  final cursors = <int>[];
  bool stuck = false;
  @override
  Future<Json> get(String path, [Json? query]) async {
    final after = query!['after'] as int;
    cursors.add(after);
    return {
      'items': [
        {
          'turn': stuck ? after : after + 1,
          'question': 'q$after',
          'answer': 'a$after',
        },
      ],
      'hasMore': after == 0,
    };
  }
}

void main() {
  test('对话与 Agent 在相同 ID 下也隔离消息、关联案件和草稿', () {
    final c = Conversations();
    c.created('same');
    c.thread.add(('chat', 'reply'));
    c.toggle('草稿一');
    expect(c.messages, isEmpty);
    expect(c.draft, isEmpty);
    c.pendingCase = 'case1';
    c.created('same');
    c.thread.add(('task', 'result'));
    c.toggle('草稿二');
    expect(c.caseId, isNull);
    expect(c.messages.single.$1, 'chat');
    expect(c.draft, '草稿一');
    c.forget(false, 'same');
    expect(c.id, isNull);
    expect(c.draft, isEmpty);
    c.toggle('');
    expect(c.caseId, 'case1');
    expect(c.messages.single.$2, 'result');
    expect(c.draft, '草稿二');
  });
  test('新建草稿和不同历史会话互不覆盖', () {
    final c = Conversations();
    c.select('未发送', 'one');
    c.select('甲', 'two');
    c.select('乙', 'one');
    expect(c.draft, '甲');
    c.select('甲修改', null);
    expect(c.draft, '未发送');
    c.created('three');
    expect(c.draft, isEmpty);
    c.select('', null);
    expect(c.draft, isEmpty);
    c.select('', 'two');
    expect(c.draft, '乙');
  });
  test('已绑定案件不会自动带到新 Agent 会话', () {
    final c = Conversations();
    c.toggle('');
    c.pendingCase = 'case';
    c.created('session');
    expect(c.caseId, 'case');
    c.select('', null);
    expect(c.caseId, isNull);
  });
  test('历史分页使用最后一个 turn', () async {
    final api = Pages();
    expect(await readChat(api, 'id', () => true), [('q0', 'a0'), ('q1', 'a1')]);
    expect(api.cursors, [0, 1]);
  });
  test('分页无进展时终止请求', () async {
    final api = Pages()..stuck = true;
    await expectLater(readChat(api, 'id', () => true), throwsA(isA<Failure>()));
    expect(api.cursors, [0]);
  });
}
