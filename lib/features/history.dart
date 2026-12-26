part of '../application.dart';

class ConversationHistory extends StatefulWidget {
  const ConversationHistory(
    this.api,
    this.agent,
    this.current,
    this.onDelete, {
    this.compact = false,
    super.key,
  });
  final JurionaApi api;
  final bool agent;
  final String? current;
  final ValueChanged<String> onDelete;
  final bool compact;
  @override
  State<ConversationHistory> createState() => _HistoryState();
}

class _HistoryState extends State<ConversationHistory> {
  final rows = <Json>[];
  bool loading = false, more = true, editing = false;
  String? error;
  int offset = 0;
  bool selecting = false;
  final selected = <String>{};
  String get path => widget.agent ? '/ai/sessions' : '/ai/chats';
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
        path,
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
        await saveTitle(row, b['title'] as String);
      },
      initial: row,
    );
    if (changed && mounted) setState(() {});
  }

  Future<void> saveTitle(Json row, String title) async {
    final result = await widget.api.request(
      'PATCH',
      '$path/${row['id']}',
      data: {'title': title},
    );
    if (!mounted) return;
    row['title'] = title;
    if (result is Map && result['updatedAt'] is String) {
      row['updatedAt'] = result['updatedAt'];
      // Renaming can move a row ahead of the current pagination offset.
      if (more) offset = 0;
    }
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
      await deleteRow(id);
    } finally {
      if (mounted) setState(() => editing = false);
    }
  }

  Future<void> deleteRow(String id) async {
    await widget.api.request('DELETE', '$path/$id');
    widget.onDelete(id);
    if (mounted) {
      rows.removeWhere((x) => x['id'] == id);
      selected.remove(id);
      if (offset > 0) offset--;
    }
  }

  Future<void> removeSelected() async {
    if (editing || loading || selected.isEmpty) return;
    final ids = selected.toList();
    if (!await confirm(
          context,
          '删除 ${ids.length} 条会话？',
          '选中的会话及问答将永久删除。',
          action: '删除',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() => editing = true);
    String? failure;
    try {
      for (final id in ids) {
        if (!mounted) return;
        try {
          await deleteRow(id);
        } catch (e) {
          failure ??= explain(e);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          editing = false;
          if (selected.isEmpty) selecting = false;
        });
      }
    }
    if (failure != null && mounted) {
      await notify(
        context,
        '已删除 ${ids.length - selected.length} 条，${selected.length} 条未删除。\n$failure',
      );
    }
  }

  Future<void> setPinned(Json row) async {
    if (editing || loading) return;
    setState(() => editing = true);
    try {
      final result = await widget.api.request(
        'PATCH',
        '$path/${row['id']}',
        data: {'pinned': row['pinnedAt'] == null},
      );
      if (mounted && result is Map) {
        row['pinnedAt'] = result['pinnedAt'];
        // Changing sort order invalidates an offset into the old ordering.
        if (more) offset = 0;
      }
    } finally {
      if (mounted) setState(() => editing = false);
    }
  }

  List<Json> get orderedRows => [...rows]
    ..sort((a, b) {
      final aPin = DateTime.tryParse('${a['pinnedAt']}');
      final bPin = DateTime.tryParse('${b['pinnedAt']}');
      if (aPin == null && bPin != null) return 1;
      if (aPin != null && bPin == null) return -1;
      if (aPin != null && bPin != null) {
        final order = bPin.compareTo(aPin);
        if (order != 0) return order;
      }
      final order = '${b['updatedAt'] ?? ''}'.compareTo(
        '${a['updatedAt'] ?? ''}',
      );
      return order != 0 ? order : '${b['id']}'.compareTo('${a['id']}');
    });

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
      label: row['pinnedAt'] == null ? '置顶' : '取消置顶',
      glyph: _historyPin,
      onPressed: () => guard(context, () => setPinned(row)),
    ),
    PopupMenuItem(
      label: '多选',
      glyph: Glyphs.check,
      onPressed: () => setState(() {
        selecting = true;
        selected.add(row['id'] as String);
      }),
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
      await showFloatingDialog<String>(
        context: context,
        child: _RenameConversationDialog(
          titleOf(row),
          (title) => saveTitle(row, title),
        ),
      );
    } finally {
      if (mounted) setState(() => editing = false);
    }
  }

  Widget mobileHistory(BuildContext c) {
    final ordered = orderedRows;
    return PopScope(
      canPop: !editing,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selecting
                        ? '已选 ${selected.length} 条'
                        : widget.agent
                        ? 'Agent 会话'
                        : '历史对话',
                    style: AppTextStyle.headline.of(c),
                  ),
                ),
                if (selecting)
                  TextButton(
                    onPressed: editing
                        ? null
                        : () => setState(() {
                            selecting = false;
                            selected.clear();
                          }),
                    child: const Text('取消'),
                  )
                else
                  icon(
                    Glyphs.close,
                    '关闭历史会话',
                    editing ? null : () => Navigator.pop(c),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                if (!selecting)
                  TextButton(
                    onPressed: editing
                        ? null
                        : () => Navigator.pop(c, <String, dynamic>{}),
                    child: const Text('新建会话'),
                  ),
                if (rows.isEmpty && !loading && error == null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: muted(c, '还没有历史会话'),
                  ),
                for (final row in ordered) compactRow(c, row),
                if (error != null) muted(c, error!),
                if (loading)
                  const Center(child: ActivityIndicator())
                else if (more && !editing)
                  TextButton(
                    onPressed: load,
                    child: Text(error == null ? '加载更多' : '重试'),
                  ),
              ],
            ),
          ),
          if (selecting)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: OutlinedButton(
                onPressed: editing || selected.isEmpty ? null : removeSelected,
                child: Text(editing ? '正在删除…' : '删除所选'),
              ),
            ),
        ],
      ),
    );
  }

  Widget compactRow(BuildContext c, Json row) {
    final id = row['id'] as String;
    final checked = selected.contains(id);
    final active = selecting ? checked : widget.current == id;
    final title = titleOf(row);
    void check() => setState(() {
      if (!selected.add(id)) selected.remove(id);
    });
    return ContextMenuRegion(
      key: ValueKey(id),
      menuItems: selecting || editing || loading ? null : sessionActions(row),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: PressRegion(
          shape: AppShape.md,
          fill: active ? c.colorScheme.primaryContainer : null,
          onTap: editing
              ? null
              : selecting
              ? check
              : () => Navigator.pop(c, row),
          child: ListRow(
            minHeight: 44,
            minVerticalPadding: 3,
            horizontalTitleGap: 3,
            padding: const EdgeInsets.only(left: 8, right: 2),
            leading: selecting
                ? Checkbox(
                    value: checked,
                    onChanged: editing ? null : (_) => check(),
                    isCircle: true,
                  )
                : GlyphIcon(
                    row['pinnedAt'] != null ? _historyPin : _chatGlyph,
                    size: 15,
                  ),
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(c, emphasized: active),
            ),
            subtitle: Text(
              detailsOf(row),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption2.of(c),
            ),
            trailing: selecting
                ? null
                : PopupAnchor(
                    targetBuilder: (open) => IconButton(
                      tooltip: '管理 $title',
                      iconSize: 17,
                      icon: const GlyphIcon(Glyphs.more),
                      onPressed: editing || loading ? null : open,
                    ),
                    popupBuilder: (_) => PopupMenu(items: sessionActions(row)),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    if (widget.compact) return mobileHistory(c);
    return menuBody(c, widget.agent ? 'Agent 会话' : '历史对话', [
      tile(
        c,
        '新建会话',
        glyph: plusIcon,
        tap: editing ? null : () => Navigator.pop(c, <String, dynamic>{}),
      ),
      if (rows.isEmpty && !loading && error == null) muted(c, '还没有历史会话'),
      for (final row in orderedRows)
        tile(
          c,
          titleOf(row),
          sub: detailsOf(row),
          selected: widget.current == row['id'],
          tap: editing ? null : () => Navigator.pop(c, row),
          end: icon(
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

const _historyPin = Glyph([
  GlyphPath(
    'M14 3L21 10L18 11L15 14L14 18L6 10L10 9L13 6Z M10 14L4 20',
    role: GlyphRole.line,
  ),
]);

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
