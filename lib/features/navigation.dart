part of '../application.dart';

const _shortcutGlyph = Glyph([
  GlyphPath(
    'M9 15L15 9 M8 17L6 19Q3 22 1 19Q-1 17 2 14L7 9Q10 6 13 9 M11 15Q14 18 17 15L22 10Q25 7 22 5Q20 3 17 6L15 8',
    role: GlyphRole.line,
  ),
]);

class _NavigationPage extends StatefulWidget {
  const _NavigationPage(this.api, this.openApp, {this.defaults = false});
  final JurionaApi api;
  final void Function(BuildContext, String)? openApp;
  final bool defaults;

  @override
  State<_NavigationPage> createState() => _NavigationState();
}

class _NavigationState extends State<_NavigationPage> {
  bool favorites = false, showHidden = false, saving = false;
  JurionaApi get api => widget.api;
  String get path => widget.defaults ? '/admin/navigation' : '/me/navigation';

  Future<void> change(
    BuildContext c,
    VoidCallback reload,
    Future<void> Function() action,
  ) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await guard(c, () async {
        await action();
        if (mounted) reload();
      });
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> editLink(
    BuildContext c,
    VoidCallback reload, [
    Json? row,
  ]) async {
    if (await edit(
      c,
      row == null ? '添加导航' : '编辑导航',
      const [
        Field('title', '名称', required: true),
        Field(
          'kind',
          '类型',
          initial: 'web',
          choices: {'web': '网页', 'app': '站内页面'},
        ),
        Field('target', '链接目标', required: true, hint: 'https://… 或 /cases'),
      ],
      (body) async {
        await api.request(
          row == null ? 'POST' : 'PATCH',
          row == null ? path : '$path/${row['id']}',
          data: body,
        );
      },
      initial: row ?? {},
      note: '站内示例：/cases、/cases/statistics、/laws、/clients、/finance。',
    )) {
      reload();
    }
  }

  void open(BuildContext c, Json row) {
    final target = row['target'] as String;
    if (row['kind'] == 'app') {
      widget.openApp?.call(c, target);
      return;
    }
    final url = Uri.tryParse(target);
    if (url == null ||
        !['https', 'http'].contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      unawaited(notify(c, '无效网页链接'));
    } else {
      guard(c, () async {
        if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
          throw const Failure('无法打开链接');
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    () => api.items(path, widget.defaults ? null : {'includeHidden': 'true'}),
    (c, rows, reload) {
      final visible = rows
          .where(
            (row) =>
                (showHidden || row['hidden'] != true) &&
                (!favorites || row['favorite'] == true),
          )
          .toList();
      return page([
        heading(
          c,
          widget.defaults ? '全员默认导航' : '常用导航',
          TonalButton(
            label: '添加导航',
            glyph: plusIcon,
            onPressed: saving ? null : () => editLink(c, reload),
          ),
        ),
        if (!widget.defaults) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TonalButton(
                label: favorites ? '显示全部' : '仅看收藏',
                onPressed: () => setState(() => favorites = !favorites),
              ),
              TonalButton(
                label: showHidden ? '不显示隐藏项' : '管理隐藏项',
                onPressed: () => setState(() => showHidden = !showHidden),
              ),
              if (apiUser(c)['isAdmin'] == true)
                TonalButton(
                  label: '管理默认导航',
                  onPressed: () async {
                    await showPage(
                      c,
                      '管理默认导航',
                      _NavigationPage(api, widget.openApp, defaults: true),
                    );
                    reload();
                  },
                ),
            ],
          ),
          gap,
        ],
        if (visible.isEmpty) muted(c, '暂无导航入口'),
        for (final row in visible)
          tile(
            c,
            row['title'],
            glyph: _shortcutGlyph,
            sub: join([
              if (row['isDefault'] == true) '公共',
              if (row['favorite'] == true) '已收藏',
              if (row['hidden'] == true) '已隐藏',
              row['target'],
            ]),
            tap: widget.openApp == null ? null : () => open(c, row),
            end: PopupAnchor(
              targetBuilder: (open) =>
                  icon(Glyphs.more, '管理 ${row['title']}', saving ? null : open),
              popupBuilder: (_) {
                final i = rows.indexOf(row);
                Future<void> preferences(Json body) =>
                    change(c, reload, () async {
                      await api.request(
                        'PATCH',
                        '$path/${row['id']}/preferences',
                        data: body,
                      );
                    });
                Future<void> reorder(int distance) => change(
                  c,
                  reload,
                  () async {
                    final ids = rows.map((item) => item['id']).toList();
                    ids.insert(i + distance, ids.removeAt(i));
                    await api.request('PUT', '$path/order', data: {'ids': ids});
                  },
                );
                return PopupMenu(
                  items: [
                    if (widget.defaults || row['isDefault'] != true)
                      PopupMenuItem(
                        label: '编辑',
                        onPressed: () => editLink(c, reload, row),
                      ),
                    if (!widget.defaults) ...[
                      PopupMenuItem(
                        label: row['favorite'] == true ? '取消收藏' : '收藏',
                        onPressed: () =>
                            preferences({'favorite': row['favorite'] != true}),
                      ),
                      PopupMenuItem(
                        label: row['hidden'] == true ? '恢复显示' : '隐藏',
                        onPressed: () =>
                            preferences({'hidden': row['hidden'] != true}),
                      ),
                    ],
                    PopupMenuItem(
                      label: '上移',
                      onPressed: i == 0 ? null : () => reorder(-1),
                    ),
                    PopupMenuItem(
                      label: '下移',
                      onPressed: i + 1 == rows.length ? null : () => reorder(1),
                    ),
                    if (widget.defaults || row['isDefault'] != true)
                      PopupMenuItem(
                        label: '删除',
                        danger: true,
                        onPressed: () async {
                          if (await confirm(
                                c,
                                '删除导航？',
                                row['title'],
                                action: '删除',
                                danger: true,
                              ) &&
                              c.mounted) {
                            await change(
                              c,
                              reload,
                              () async => await api.request(
                                'DELETE',
                                '$path/${row['id']}',
                              ),
                            );
                          }
                        },
                      ),
                  ],
                );
              },
            ),
          ),
      ]);
    },
  );
}
