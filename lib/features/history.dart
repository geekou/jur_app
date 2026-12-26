part of '../application.dart';

class ConversationHistory extends StatefulWidget {
  const ConversationHistory(
    this.api,
    this.agent,
    this.current,
    this.onDelete, {
    this.mobileSheet = false,
    super.key,
  });
  final JurionaApi api;
  final bool agent;
  final String? current;
  final ValueChanged<String> onDelete;
  final bool mobileSheet;
  @override
  State<ConversationHistory> createState() => _HistoryState();
}

class _HistoryState extends State<ConversationHistory> {
  final rows = <Json>[];
  bool loading = false, more = true, editing = false;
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

  List<PopupMenuItem> sessionActions(Json row) => [
    PopupMenuItem(
      label: '重命名',
      glyph: _writeGlyph,
      onPressed: () => guard(context, () => renameMobile(row)),
    ),
    PopupMenuItem(
      label: '删除',
      glyph: _trashGlyph,
      danger: true,
      onPressed: () => guard(context, () => remove(row)),
    ),
  ];

  Future<void> renameMobile(Json row) async {
    if (editing || loading) return;
    setState(() => editing = true);
    try {
      final title = await showFloatingDialog<String>(
        context: context,
        child: _RenameConversationDialog(titleOf(row), (title) async {
          await widget.api.request(
            'PATCH',
            '/ai/chats/${row['id']}',
            data: {'title': title},
          );
        }),
      );
      if (title != null && mounted) row['title'] = title;
    } finally {
      if (mounted) setState(() => editing = false);
    }
  }

  Widget mobileHistory(BuildContext c) => SizedBox(
    height: math.min(MediaQuery.sizeOf(c).height * .75, 580),
    child: Column(
      children: [
        bar(
          c,
          widget.agent ? 'Agent 会话' : '历史对话',
          actions: [
            icon(
              Glyphs.close,
              '关闭历史会话',
              editing ? null : () => Navigator.pop(c),
            ),
          ],
        ),
        Expanded(
          child: page([
            tile(
              c,
              '新建会话',
              glyph: plusIcon,
              tap: editing ? null : () => Navigator.pop(c, <String, dynamic>{}),
            ),
            if (widget.agent) muted(c, '当前服务不支持重命名或删除 Agent 会话。'),
            if (rows.isEmpty && !loading && error == null) muted(c, '还没有历史会话'),
            for (final row in rows)
              ContextMenuRegion(
                key: ValueKey(row['id']),
                menuItems: widget.agent || editing || loading
                    ? null
                    : sessionActions(row),
                child: tile(
                  c,
                  titleOf(row),
                  sub: detailsOf(row),
                  glyph: aiIcon,
                  selected: widget.current == row['id'],
                  tap: editing ? null : () => Navigator.pop(c, row),
                  end: widget.agent
                      ? null
                      : PopupAnchor(
                          targetBuilder: (open) => icon(
                            Glyphs.more,
                            '管理 ${titleOf(row)}',
                            editing || loading ? null : open,
                          ),
                          popupBuilder: (_) =>
                              PopupMenu(items: sessionActions(row)),
                        ),
                ),
              ),
            if (error != null) muted(c, error!),
            if (loading)
              const Center(child: ActivityIndicator())
            else if (more && !editing)
              TextButton(
                onPressed: load,
                child: Text(error == null ? '加载更多' : '重试'),
              ),
          ]),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context;
    if (widget.mobileSheet) return mobileHistory(c);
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

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog(this.title, this.save);
  final String title;
  final Future<void> Function(String) save;
  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final input = TextEditingController(text: widget.title);
  bool busy = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    final title = input.text.trim();
    if (title.isEmpty || title.runes.length > 120) {
      setState(() => error = '请输入 1–120 个字符的会话名称');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save(title);
      if (mounted) Navigator.pop(context, title);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = explain(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: '重命名对话',
      hasFields: true,
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? '保存中…' : '保存'),
        ),
      ],
      child: TextField(
        controller: input,
        autofocus: true,
        enabled: !busy,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(),
        decoration: InputDecoration(hintText: '对话名称', errorText: error),
      ),
    ),
  );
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
