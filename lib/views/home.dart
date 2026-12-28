part of '../application.dart';

class Home extends StatelessWidget {
  const Home(this.api, this.user, this.open, {super.key});
  final JurionaApi api;
  final Json user;
  final ValueChanged<(int, bool)> open;
  @override
  Widget build(BuildContext context) => Remote(
    () async => (await (
      api.get('/dashboard'),
      api.items('/cases'),
      api.items('/calendar-events'),
      api.items('/tasks'),
    ).wait),
    (c, data, reload) {
      final now = DateTime.now();
      final today = day(now);
      final events = data.$3.where(
        (e) =>
            e['status'] == 'pending' &&
            timeOf(e['startsAt'] ?? e['dueDate']).startsWith(today),
      );
      final tasks = data.$4.where((e) => e['status'] == 'pending').toList()
        ..sort(
          (a, b) => (a['dueAt'] ?? 'z').toString().compareTo(
            (b['dueAt'] ?? 'z').toString(),
          ),
        );
      final hearings = _jsonRows(data.$1['upcomingHearings']);
      final stats = [
        ('在办案件', 'activeCases', 0, false),
        ('待办事项', 'pendingTasks', 2, false),
        ('待处理日程', 'pendingEvents', 2, true),
      ];
      return page([
        muted(
          c,
          '${now.month} 月 ${now.day} 日  ·  星期${'一二三四五六日'[now.weekday - 1]}',
        ),
        const SizedBox(height: 6),
        Text(
          '你好，${user['displayName']}',
          style: AppTextStyle.title1.of(c, emphasized: true),
        ),
        gap,
        panel(
          c,
          Row(
            children: [
              for (final s in stats)
                Expanded(
                  child: PressRegion(
                    onTap: () => open((s.$3, s.$4)),
                    child: Column(
                      children: [
                        Text(
                          '${data.$1[s.$2] ?? '—'}',
                          style: AppTextStyle.title1
                              .of(c, emphasized: true)
                              .copyWith(color: c.colorScheme.primary),
                        ),
                        muted(c, s.$1),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TonalButton(
              label: '新建案件',
              glyph: caseIcon,
              onPressed: () async {
                if (await caseForm(c, api)) {
                  reload();
                }
              },
            ),
            TonalButton(
              label: '加日程',
              glyph: calendarIcon,
              onPressed: () async {
                if (await planForm(c, api, true)) {
                  reload();
                }
              },
            ),
            TonalButton(
              label: '记待办',
              glyph: plusIcon,
              onPressed: () async {
                if (await planForm(c, api, false)) {
                  reload();
                }
              },
            ),
          ],
        ),
        heading(
          c,
          '今日日程',
          TonalButton(label: '全部', onPressed: () => open((2, true))),
        ),
        if (events.isEmpty) muted(c, '今天没有待处理日程'),
        for (final x in events) planTile(c, api, x, true, reload),
        heading(c, '近期开庭 · 未来 7 天'),
        if (hearings.isEmpty) muted(c, '未来 7 天没有开庭安排'),
        for (final hearing in hearings)
          tile(
            c,
            hearing['title'],
            glyph: calendarIcon,
            sub: join([
              timeOf(hearing['hearingAt']),
              hearing['courtName'],
              hearing['courtDivision'],
              hearing['courtCaseNumber'],
            ]),
            tap: () async {
              await showPage(c, '案件详情', CaseDetail(api, hearing['caseId']));
              reload();
            },
          ),
        heading(c, '临期待办'),
        if (tasks.isEmpty) muted(c, '暂无待办'),
        for (final x in tasks.take(4)) planTile(c, api, x, false, reload),
        heading(
          c,
          '最近案件',
          TonalButton(label: '全部', onPressed: () => open((0, false))),
        ),
        if (data.$2.isEmpty) muted(c, '暂无案件'),
        for (final x in data.$2.take(5))
          caseTile(c, x, () async {
            await showPage(c, '案件详情', CaseDetail(api, x['id']));
            reload();
          }),
      ]);
    },
  );
}
