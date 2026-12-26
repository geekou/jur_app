import '../core/api.dart';

typedef ThreadKey = ({bool agent, String? id});
typedef Turn = (String, String);

/// Only held in memory during the signed-in session. New draft slots are
/// separate for ordinary chat and agent sessions.
class Conversations {
  final _selected = <bool, String>{};
  final _drafts = <ThreadKey, String>{};
  final _turns = <ThreadKey, List<Turn>>{};
  final _cases = <String, String>{};
  bool agent = false;
  String? pendingCase;
  ThreadKey get key => (agent: agent, id: _selected[agent]);
  String? get id => key.id;
  String? get caseId => !agent
      ? null
      : id == null
      ? pendingCase
      : _cases[id];
  String get draft => _drafts[key] ?? '';
  List<Turn> get messages => _turns[key] ?? const [];
  List<Turn> get thread => _turns.putIfAbsent(key, () => []);

  void store(String value) {
    if (value.isEmpty) {
      _drafts.remove(key);
    } else {
      _drafts[key] = value;
    }
  }

  void toggle(String text) {
    store(text);
    agent = !agent;
  }

  void select(
    String text,
    String? next, {
    String? linked,
    List<Turn>? history,
  }) {
    store(text);
    if (next == null) {
      _selected.remove(agent);
      return;
    }
    _selected[agent] = next;
    if (agent) {
      if (linked == null) {
        _cases.remove(next);
      } else {
        _cases[next] = linked;
      }
    }
    if (history != null) {
      _turns[key] = history;
    }
  }

  void created(String next) {
    final linked = caseId;
    store('');
    select('', next, linked: linked);
    if (agent) pendingCase = null;
  }

  void forget(bool mode, String target) {
    final removed = (agent: mode, id: target);
    _drafts.remove(removed);
    _turns.remove(removed);
    if (mode) _cases.remove(target);
    if (_selected[mode] == target) _selected.remove(mode);
  }
}

Future<List<Turn>> readChat(
  JurionaApi api,
  String id,
  bool Function() active, {
  bool agent = false,
  void Function(int, Json)? onTurn,
}) async {
  final result = <Turn>[];
  var after = 0;
  while (active()) {
    final data = await api.get(
      '/ai/${agent ? 'sessions' : 'chats'}/$id/messages',
      {if (agent) 'offset': after else 'after': after, 'limit': 50},
    );
    final rows = data['items'] as List;
    for (final t in rows.cast<Json>()) {
      onTurn?.call(result.length, t);
      result.add((t['question'] as String, t['answer'] as String));
    }
    if (data['hasMore'] != true) return result;
    final next = agent
        ? after + rows.length
        : (rows.lastOrNull?['turn'] as int? ?? after);
    if (next <= after) {
      throw const Failure('历史记录分页异常，请刷新后重试');
    }
    after = next;
  }
  throw const Failure('会话已关闭');
}
