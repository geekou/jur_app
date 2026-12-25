part of '../application.dart';

class AppShell extends StatefulWidget {
  const AppShell(this.api, this.user, {super.key});
  final JurionaApi api;
  final Json user;
  @override
  State<AppShell> createState() => _ShellState();
}

class _ShellState extends State<AppShell> {
  int index = 0, section = 0, law = 0;
  bool expanded = true;
  int generation = 0;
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

  Future<void> menu() async {
    if (index == 2) {
      aiKey.currentState?.history();
      return;
    }
    final cases = index == 1;
    final titles = cases ? caseTabs : ['法规导航', '法律资讯'];
    final glyphs = cases ? caseIcons : [lawIcon, mailIcon];
    final picked = await drawer<int>(
      context,
      Builder(
        builder: (c) => menuBody(c, mainTabs[index], [
          for (var i = 0; i < titles.length; i++)
            tile(
              c,
              titles[i],
              glyph: glyphs[i],
              selected: i == (cases ? section : law),
              tap: () => Navigator.pop(c, i),
            ),
        ]),
      ),
    );
    if (mounted && picked != null) {
      setState(() {
        if (cases) {
          section = picked;
        } else {
          law = picked;
        }
      });
    }
  }

  void global() => showPage(
    context,
    '全局搜索',
    Lookup(
      '搜索案件名称、案由或客户',
      (q) => q.isEmpty
          ? const Center(child: Text('输入关键词搜索案件和客户'))
          : Remote(
              () => api.items('/search', {'q': q}),
              (c, rows, reload) => page([
                if (rows.isEmpty) const Text('没有匹配结果'),
                for (final x in rows)
                  tile(
                    c,
                    x['headline'],
                    sub: x['summary'],
                    glyph: x['resourceType'] == 'case' ? caseIcon : personIcon,
                    tap: () => guard(c, () async {
                      if (x['resourceType'] == 'case') {
                        await showPage(c, '案件详情', CaseDetail(api, x['id']));
                      } else {
                        final info = await api.get('/clients/${x['id']}');
                        if (c.mounted) {
                          await clientForm(c, api, info);
                        }
                      }
                      reload();
                    }),
                  ),
              ]),
            ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final c = context,
        mobile = ViewScope.isMobileOf(c),
        width = MediaQuery.sizeOf(c).width;
    final tabs = mobile
        ? mainTabs
        : ['首页', ...caseTabs, 'AI', '法规导航', '法律资讯', '我的'];
    final navIndex = mobile
        ? index
        : switch (index) {
            0 => 0,
            1 => section + 1,
            2 => 6,
            3 => 7 + law,
            _ => 9,
          };
    final glyphs = [
      homeIcon,
      ...caseIcons,
      aiIcon,
      lawIcon,
      mailIcon,
      personIcon,
    ];
    final title = switch (index) {
      1 => caseTabs[section],
      3 => law == 0 ? '法规导航' : '法律资讯',
      2 => 'AI 助手',
      _ => mainTabs[index],
    };
    final content = switch (index) {
      0 => Home(api, widget.user, (s) => select(1, sub: s)),
      1 => switch (section) {
        0 => Cases(api),
        1 => Clients(api),
        2 => Planner(api),
        3 => Library(api, 'templates'),
        _ => Finance(api),
      },
      3 => Library(api, law == 0 ? 'laws' : 'news'),
      4 => Profile(api, widget.user),
      _ => const SizedBox.shrink(),
    };
    final body = Column(
      children: [
        bar(
          c,
          title,
          leading: (mobile && (index == 1 || index == 3)) || index == 2
              ? icon(menuIcon, '展开菜单', menu)
              : null,
          actions: [
            if (!mobile && width >= 680)
              SizedBox(
                width: math.min(320, width * .29),
                child: PressRegion(
                  onTap: global,
                  shape: AppShape.full,
                  fill: c.colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        const GlyphIcon(Glyphs.search, size: 17),
                        const SizedBox(width: 8),
                        Expanded(child: muted(c, '搜索案件、客户')),
                      ],
                    ),
                  ),
                ),
              )
            else if (index == 0 || !mobile)
              icon(Glyphs.search, '全局搜索', global),
            if (!mobile) icon(personIcon, '个人中心', () => select(4)),
            if (index != 2) icon(refreshIcon, '刷新', () => select(index)),
          ],
        ),
        Expanded(
          child: IndexedStack(
            index: index == 2 ? 1 : 0,
            children: [
              KeyedSubtree(
                key: ValueKey('$generation/$index/$section/$law'),
                child: content,
              ),
              AiPage(api, key: aiKey),
            ],
          ),
        ),
        if (mobile && MediaQuery.viewInsetsOf(c).bottom == 0)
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
          ? body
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
                    if (i == 7 || i == 8) {
                      law = i - 7;
                    }
                    select(
                      i == 0
                          ? 0
                          : i < 6
                          ? 1
                          : i == 6
                          ? 2
                          : i < 9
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
