part of '../application.dart';

class AppShell extends StatefulWidget {
  const AppShell(
    this.api,
    this.user, {
    super.key,
    required this.onThemeModeChanged,
  });
  final JurionaApi api;
  final Json user;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  @override
  State<AppShell> createState() => _ShellState();
}

class _ShellState extends State<AppShell> {
  int index = 0, section = 0, law = 0;
  bool expanded = true;
  int generation = 0;
  bool plannerEvents = false;
  double swipeStart = 0;
  JurionaApi get api => widget.api;
  final aiKey = GlobalKey<_AiState>();
  void select(int v, {int? sub}) {
    setState(() {
      index = v;
      if (sub != null) {
        section = sub;
      }
      generation++;
    });
  }

  void finishSwipe(DragEndDetails details) {
    final distance = details.globalPosition.dx - swipeStart;
    if (distance.abs() < 56) return;
    final next = index + (distance < 0 ? 1 : -1);
    if (next < 0 || next >= mainTabs.length) return;
    FocusScope.of(context).unfocus();
    select(next);
  }

  void openNavigation(BuildContext c, String route) {
    final destination = switch (route) {
      '/' || '/home' => (0, null),
      '/cases' => (1, 0),
      '/clients' => (1, 1),
      '/tasks' || '/calendar-events' => (1, 2),
      '/templates' => (1, 3),
      '/finance' => (1, 4),
      '/ai' => (2, null),
      '/laws' || '/news' => (3, null),
      '/profile' || '/me' => (4, null),
      _ => null,
    };
    if (destination != null) {
      if (destination.$1 == 3) law = route == '/news' ? 1 : 0;
      if (destination.$2 == 2) plannerEvents = route == '/calendar-events';
      select(destination.$1, sub: destination.$2);
    } else if (route == '/cases/statistics') {
      showPage(c, '案件统计', _CaseStatistics(api));
    } else if (Uri.tryParse(route)?.pathSegments case ['cases', final id]) {
      showPage(c, '案件详情', CaseDetail(api, id));
    } else if (Uri.tryParse(route)?.pathSegments case ['laws', final id]) {
      readLaw(c, api, id);
    } else if (Uri.tryParse(route)?.pathSegments case ['clients', final id]) {
      showPage(c, '客户详情', ClientDetail(api, id));
    } else {
      unawaited(notify(c, '当前 App 无法打开此站内入口：$route'));
    }
  }

  Widget mobileMenu() => PopupAnchor(
    placement: PopupPlacement.overAnchorStart,
    targetBuilder: (open) => icon(menuIcon, '展开菜单', open),
    popupBuilder: (_) {
      final cases = index == 1;
      final titles = cases ? caseTabs : const ['法规导航', '法律资讯', '常用导航'];
      final glyphs = cases
          ? caseIcons
          : const [lawIcon, mailIcon, _shortcutGlyph];
      return PopupMenu(
        items: [
          for (var i = 0; i < titles.length; i++)
            PopupMenuItem(
              label: titles[i],
              glyph: glyphs[i],
              checked: i == (cases ? section : law),
              onPressed: () {
                if (!mounted) return;
                setState(() {
                  if (cases) {
                    section = i;
                  } else {
                    law = i;
                  }
                });
              },
            ),
        ],
      );
    },
  );

  Future<void> quickCreate(BuildContext c, int action) async {
    final saving = switch (action) {
      0 => caseForm(c, api, bottomSheet: true),
      1 => clientForm(c, api, bottomSheet: true),
      2 => planForm(c, api, false, bottomSheet: true),
      _ => financialEntryForm(c, api, bottomSheet: true),
    };
    final saved = await saving;
    if (saved && mounted && c.mounted) {
      setState(() => generation++);
    }
  }

  void openSearchResult(BuildContext c, Json result) {
    Navigator.of(c).pop();
    if (result['resourceType'] == 'case') {
      showPage(c, '案件详情', CaseDetail(api, result['id']));
    } else {
      showPage(c, '客户详情', ClientDetail(api, result['id']));
    }
  }

  void refreshCurrent() {
    if (index == 2) {
      final ai = aiKey.currentState;
      if (ai != null) unawaited(ai.refresh());
    } else {
      select(index);
    }
  }

  Widget topActions(BuildContext c, {bool mobileAi = false}) =>
      TonalButtonGroup(
        size: TonalButtonSize.section,
        children: [
          PopupAnchor(
            targetBuilder: (open) => icon(plusIcon, '新建', open),
            popupBuilder: (_) => PopupMenu(
              items: [
                PopupMenuItem(
                  label: '新建案件',
                  glyph: caseIcon,
                  onPressed: () => quickCreate(c, 0),
                ),
                PopupMenuItem(
                  label: '新建客户',
                  glyph: personIcon,
                  onPressed: () => quickCreate(c, 1),
                ),
                PopupMenuItem(
                  label: '新建待办',
                  glyph: calendarIcon,
                  onPressed: () => quickCreate(c, 2),
                ),
                PopupMenuItem(
                  label: '新建流水',
                  glyph: cashIcon,
                  onPressed: () => quickCreate(c, 3),
                ),
              ],
            ),
          ),
          PopupAnchor(
            placement: PopupPlacement.overAnchorEnd,
            targetBuilder: (open) => icon(Glyphs.search, '搜索', open),
            popupBuilder: (_) => GlobalSearchPanel(
              api,
              onSelected: (result) => openSearchResult(c, result),
            ),
          ),
          PopupAnchor(
            targetBuilder: (open) => icon(Glyphs.more, '更多', open),
            popupBuilder: (context) {
              final dark = context.colorScheme.brightness == Brightness.dark;
              return PopupMenu(
                items: [
                  PopupMenuItem(
                    label: '刷新',
                    glyph: refreshIcon,
                    onPressed: refreshCurrent,
                  ),
                  PopupMenuItem(
                    label: dark ? '切换到浅色' : '切换到深色',
                    glyph: settingsIcon,
                    onPressed: () => widget.onThemeModeChanged(
                      dark ? ThemeMode.light : ThemeMode.dark,
                    ),
                  ),
                  if (mobileAi)
                    PopupMenuItem(
                      section: const PopupMenuSection(),
                      label: '写入提案',
                      glyph: Glyphs.check,
                      onPressed: () => showPage(c, '写入提案', Proposals(api)),
                    ),
                ],
              );
            },
          ),
        ],
      );
  @override
  Widget build(BuildContext context) {
    final c = context,
        mobile = ViewScope.isMobileOf(c),
        width = MediaQuery.sizeOf(c).width;
    final tabs = mobile
        ? mainTabs
        : ['首页', ...caseTabs, 'AI', '法规导航', '法律资讯', '我的', '常用导航'];
    final navIndex = mobile
        ? index
        : switch (index) {
            0 => 0,
            1 => section + 1,
            2 => 6,
            3 => law == 2 ? 10 : 7 + law,
            _ => 9,
          };
    final glyphs = [
      homeIcon,
      ...caseIcons,
      aiIcon,
      lawIcon,
      mailIcon,
      personIcon,
      _shortcutGlyph,
    ];
    final title = switch (index) {
      1 => caseTabs[section],
      3 => const ['法规导航', '法律资讯', '常用导航'][law],
      2 => 'AI 助手',
      _ => mainTabs[index],
    };
    final content = switch (index) {
      0 => Home(api, widget.user, (target) {
        plannerEvents = target.$2;
        select(1, sub: target.$1);
      }),
      1 => switch (section) {
        0 => Cases(api),
        1 => Clients(api),
        2 => Planner(api, initialEvents: plannerEvents),
        3 => Library(api, 'templates'),
        _ => Finance(api),
      },
      3 =>
        law == 2
            ? _NavigationPage(api, openNavigation)
            : Library(api, law == 0 ? 'laws' : 'news'),
      4 => Profile(api, widget.user),
      _ => const SizedBox.shrink(),
    };
    final body = Column(
      children: [
        if (!mobile || index != 2)
          bar(
            c,
            title,
            leading: switch ((mobile, index)) {
              (true, 1 || 3) => mobileMenu(),
              (false, 2) => icon(
                menuIcon,
                '展开菜单',
                () => aiKey.currentState?.history(),
              ),
              _ => null,
            },
            actions: [topActions(c)],
          ),
        Expanded(
          child: IndexedStack(
            index: index == 2 ? 1 : 0,
            children: [
              KeyedSubtree(
                key: ValueKey('$generation/$index/$section/$law'),
                child: content,
              ),
              AiPage(
                api,
                key: aiKey,
                mobileActions: (ctx) => topActions(ctx, mobileAi: true),
              ),
            ],
          ),
        ),
        if (mobile && index != 2 && MediaQuery.viewInsetsOf(c).bottom == 0)
          NavigationDock(
            destinations: [
              for (var i = 0; i < 5; i++)
                NavigationDockDestination(glyph: icons[i], label: tabs[i]),
            ],
            selectedIndex: index,
            onSelected: select,
          ),
      ],
    );
    return screen(
      c,
      mobile
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragDown: (details) {
                swipeStart = details.globalPosition.dx;
              },
              onHorizontalDragEnd: finishSwipe,
              child: body,
            )
          : Row(
              children: [
                NavigationSidebar(
                  destinations: [
                    for (var i = 0; i < tabs.length; i++)
                      SidebarDestination(glyph: glyphs[i], label: tabs[i]),
                  ],
                  selectedIndex: navIndex,
                  expanded: expanded && width >= 920,
                  onToggle: width < 920
                      ? null
                      : () => setState(() => expanded = !expanded),
                  onSelected: (i) {
                    if (i == 7 || i == 8 || i == 10) {
                      law = i == 10 ? 2 : i - 7;
                    }
                    select(
                      i == 0
                          ? 0
                          : i < 6
                          ? 1
                          : i == 6
                          ? 2
                          : i != 9
                          ? 3
                          : 4,
                      sub: i >= 1 && i <= 5 ? i - 1 : null,
                    );
                  },
                ),
                Expanded(child: body),
              ],
            ),
    );
  }
}

class GlobalSearchPanel extends StatefulWidget {
  const GlobalSearchPanel(this.api, {super.key, required this.onSelected});
  final JurionaApi api;
  final ValueChanged<Json> onSelected;

  @override
  State<GlobalSearchPanel> createState() => _GlobalSearchPanelState();
}

class _GlobalSearchPanelState extends State<GlobalSearchPanel> {
  Timer? timer;
  String query = '';

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Surface(
      color: SurfaceLevel.floatingOf(context.colorScheme)
          .colorOf(context.colorScheme),
      shape: AppShape.xl,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(420, size.width - 40),
        height: math.min(480, size.height - 40),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              SearchField(
                autofocus: true,
                hintText: '搜索案件名称、案号、案由或客户',
                onChanged: (value) {
                  timer?.cancel();
                  timer = Timer(const Duration(milliseconds: 250), () {
                    if (mounted) setState(() => query = value.trim());
                  });
                },
              ),
              const SizedBox(height: 8),
              Expanded(
                child: query.isEmpty
                    ? Center(child: muted(context, '输入关键词搜索案件和客户'))
                    : Remote<List<Json>>(
                        () => widget.api.items('/search', {'q': query}),
                        (c, rows, _) => rows.isEmpty
                            ? Center(child: muted(c, '没有匹配结果'))
                            : ListView(
                                children: [
                                  for (final result in rows)
                                    tile(
                                      c,
                                      result['headline'],
                                      sub: result['summary'],
                                      glyph: result['resourceType'] == 'case'
                                          ? caseIcon
                                          : personIcon,
                                      tap: () => widget.onSelected(result),
                                    ),
                                ],
                              ),
                        key: ValueKey(query),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
