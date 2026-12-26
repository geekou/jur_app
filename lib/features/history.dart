part of '../application.dart';

class ConversationHistory extends StatefulWidget {
  const ConversationHistory(
    this.api,
    this.agent,
    this.current,
    this.onDelete, {
    this.onSelected,
    super.key,
  });
  final JurionaApi api;
  final bool agent;
  final String? current;
  final ValueChanged<String> onDelete;
  // PopupMenu closes itself before dispatching a selection. The desktop
  // drawer instead returns the selected row to its caller.
  final ValueChanged<Json>? onSelected;
  @override
  State<ConversationHistory> createState() => _HistoryState();
}

class _HistoryState extends State<ConversationHistory> {
  final rows = <Json>[];
  bool loading = false, more = true, editing = false;
  bool managing = false;
  String? error;
  int offset = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading || !more) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final page = await widget.api.items(
        widget.agent ? '/ai/sessions' : '/ai/chats',
        widget.agent ? null : {'offset': offset, 'limit': 30},
      );
      if (!mounted) return;
      final seen = rows.map((e) => e['id']).toSet();
      rows.addAll(page.where((x) => seen.add(x['id'])));
      offset += page.length;
      more = !widget.agent && page.length == 30;
    } catch (e) {
      error = explain(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> rename(Json row) async {
    final changed = await edit(
      context,
      '重命名对话',
      const [Field('title', '对话名称', required: true)],
      (b) async {
        if ((b['title'] as String).runes.length > 120) {
          throw const Failure('对话名称不能超过 120 个字符');
        }
        await widget.api.request('PATCH', '/ai/chats/${row['id']}', data: b);
        row['title'] = b['title'];
      },
      initial: row,
    );
    if (changed && mounted) setState(() {});
  }

  Future<void> remove(Json row) async {
    if (editing || loading) return;
    final id = row['id'] as String;
    if (!await confirm(
          context,
          '删除对话？',
          '「${row['title']}」的全部问答和未发送草稿将永久删除。',
          action: '删除',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() => editing = true);
    try {
      await widget.api.request('DELETE', '/ai/chats/$id');
      widget.onDelete(id);
      if (mounted) {
        rows.removeWhere((x) => x['id'] == id);
        if (offset > 0) offset--;
        if (rows.isEmpty) managing = false;
      }
    } finally {
      if (mounted) setState(() => editing = false);
    }
  }

  void manage(Json row) {
    final c = context;
    guard(c, () async {
      final choice = await showFloatingDialog<int>(
        context: c,
        child: Builder(
          builder: (ctx) => AlertDialog(
            title: '管理对话',
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 1),
                child: const Text('重命名'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 2),
                child: const Text('删除'),
              ),
            ],
          ),
        ),
      );
      if (!mounted) return;
      if (choice == 1) await rename(row);
      if (choice == 2) await remove(row);
    });
  }

  String titleOf(Json row) {
    final title = (row['title'] ?? '').toString();
    return title.trim().isEmpty ? '未命名会话' : title;
  }

  String detailsOf(Json row) =>
      join([if (row['caseId'] != null) '关联案件', timeOf(row['updatedAt'])]);

  Widget mobileMenu(ValueChanged<Json> select) {
    final title = widget.agent ? 'Agent 会话' : '历史对话';
    return PopupMenu(
      items: [
        PopupMenuItem(
          section: PopupMenuSection(title: title),
          label: '新建会话',
          glyph: plusIcon,
          onPressed: editing ? null : () => select(<String, dynamic>{}),
        ),
        if (!widget.agent && rows.isNotEmpty)
          PopupMenuItem(
            label: managing ? '完成管理' : '管理对话',
            glyph: managing ? Glyphs.check : Glyphs.more,
            keepsOpen: true,
            onPressed: editing
                ? null
                : () => setState(() => managing = !managing),
          ),
        for (final row in rows)
          PopupMenuItem(
            label: titleOf(row),
            subtitle: detailsOf(row).isEmpty ? null : detailsOf(row),
            glyph: managing ? Glyphs.more : aiIcon,
            checked: widget.current == row['id'],
            keepsOpen: managing,
            onPressed: editing || (managing && loading)
                ? null
                : () {
                    if (managing) {
                      manage(row);
                    } else {
                      select(row);
                    }
                  },
          ),
        if (editing || loading)
          PopupMenuItem(label: editing ? '正在删除…' : '加载中…')
        else if (more)
          PopupMenuItem(
            label: error == null ? '加载更多' : '重试',
            subtitle: error,
            keepsOpen: true,
            onPressed: load,
          )
        else if (rows.isEmpty)
          const PopupMenuItem(label: '还没有历史会话'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    final select = widget.onSelected;
    if (select != null) return mobileMenu(select);
    return menuBody(c, widget.agent ? 'Agent 会话' : '历史对话', [
      tile(
        c,
        '新建会话',
        glyph: plusIcon,
        tap: editing ? null : () => Navigator.pop(c, <String, dynamic>{}),
      ),
      if (rows.isEmpty && !loading && error == null) muted(c, '还没有历史会话'),
      for (final row in rows)
        tile(
          c,
          titleOf(row),
          sub: detailsOf(row),
          selected: widget.current == row['id'],
          tap: editing ? null : () => Navigator.pop(c, row),
          end: widget.agent
              ? null
              : icon(
                  Glyphs.more,
                  '管理对话',
                  editing || loading ? null : () => manage(row),
                ),
        ),
      if (error != null) muted(c, error!),
      if (loading || editing)
        const Center(child: ActivityIndicator())
      else if (more)
        TextButton(onPressed: load, child: Text(error == null ? '加载更多' : '重试')),
    ]);
  }
}

class AgentCasePicker extends StatelessWidget {
  const AgentCasePicker(this.api, this.current, {super.key});
  final JurionaApi api;
  final String? current;
  @override
  Widget build(BuildContext context) => Lookup(
    '搜索案件名称、案由',
    (q) => Remote(
      () => api.items('/cases', {'q': q}),
      (c, rows, _) => page([
        tile(
          c,
          '不关联案件',
          selected: current == null,
          tap: () => Navigator.pop(c, <String, dynamic>{}),
        ),
        for (final x in rows)
          caseTile(
            c,
            x,
            () => Navigator.pop(c, x),
            selected: x['id'] == current,
          ),
        if (rows.isEmpty) muted(c, '没有匹配的案件'),
      ]),
    ),
  );
}
