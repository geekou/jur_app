part of '../application.dart';

const _clientFields = [
  Field('name', '客户名称', required: true),
  Field(
    'clientType',
    '客户类型',
    initial: 'individual',
    choices: {'individual': '个人', 'company': '企业', 'other': '其他'},
  ),
  Field('phone', '电话'),
  Field('email', '联系邮箱'),
  Field('address', '地址'),
  Field('notes', '备注', lines: 4),
];

Future<bool> clientForm(
  BuildContext c,
  JurionaApi api, {
  Json? x,
  bool bottomSheet = false,
}) => edit(
  c,
  x == null ? '新建客户' : '编辑客户',
  _clientFields,
  (b) async {
    await api.request(
      x == null ? 'POST' : 'PATCH',
      x == null ? '/clients' : '/clients/${x['id']}',
      data: b,
    );
  },
  bottomSheet: bottomSheet,
  initial: x ?? {},
);

class Clients extends StatelessWidget {
  const Clients(this.api, {super.key});
  final JurionaApi api;
  @override
  Widget build(BuildContext context) => Lookup(
    '搜索客户、电话或邮箱',
    (q) => Remote(() => api.items('/clients', {'q': q}), (c, rows, reload) {
      return page([
        heading(
          c,
          '私人客户档案',
          TonalButton(
            label: '新建客户',
            onPressed: () async {
              if (await clientForm(c, api)) {
                reload();
              }
            },
          ),
        ),
        if (rows.isEmpty) muted(c, '暂无匹配客户'),
        for (final x in rows)
          tile(
            c,
            x['name'],
            glyph: personIcon,
            sub: join([x['phone'], x['email']]),
            tap: () async {
              await showPage(c, '客户详情', ClientDetail(api, x['id']));
              reload();
            },
          ),
      ]);
    }),
  );
}

class ClientDetail extends StatelessWidget {
  const ClientDetail(this.api, this.id, {super.key});
  final JurionaApi api;
  final String id;

  @override
  Widget build(BuildContext context) => Remote(
    () => api.get('/clients/$id'),
    (c, row, reload) => Remote(() => api.get('/clients/$id/cases'), (
      ctx,
      data,
      _,
    ) {
      final rows = _jsonRows(data['items']);
      return page([
        panel(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(
                c,
                row['name'],
                TonalButton(
                  label: '编辑客户',
                  onPressed: () async {
                    if (await clientForm(c, api, x: row)) reload();
                  },
                ),
              ),
              for (final field in _clientFields.skip(1))
                if (row[field.id] case final String value when value.isNotEmpty)
                  SelectableText(
                    '${field.label}：${field.choices?[value] ?? value}',
                  ),
            ],
          ),
        ),
        gap,
        heading(ctx, '关联案件 · ${data['total'] ?? rows.length} 件'),
        if (rows.isEmpty) muted(ctx, '暂无关联案件'),
        for (final item in rows)
          tile(
            ctx,
            item['title'],
            glyph: caseIcon,
            sub: join([
              if (item['isEngagementClient'] == true) '委托客户',
              for (final role in (item['partyRoles'] as List? ?? const []))
                _partyRoles[role] ?? role,
              item['caseNumber'],
              item['courtCaseNumber'],
              item['cause'],
              _caseStatus(item['status']),
            ]),
            tap: () => showPage(ctx, '案件详情', CaseDetail(api, item['id'])),
          ),
      ]);
    }),
  );
}

Future<bool> planForm(
  BuildContext c,
  JurionaApi api,
  bool event, {
  bool bottomSheet = false,
  Json? x,
  DateTime? selectedDay,
  String? caseId,
}) {
  final path = event ? '/calendar-events' : '/tasks';
  return edit(
    c,
    bottomSheet ? '新建待办' : '${x == null ? '新增' : '编辑'}${event ? '日程' : '待办'}',
    [
      const Field('title', '标题', required: true),
      if (event) ...[
        Field(
          'startsAt',
          '开始时间',
          instant: true,
          required: true,
          initial: '${day(selectedDay ?? DateTime.now())} 09:00',
        ),
        const Field('endsAt', '结束时间', instant: true),
      ] else
        Field(
          'dueAt',
          '截止时间',
          instant: true,
          initial: selectedDay == null ? '' : '${day(selectedDay)} 18:00',
        ),
      const Field('description', '说明', lines: 3),
      const Field('status', '进度', choices: statuses, initial: 'pending'),
      if ((caseId ?? x?['caseId']) != null)
        const Field(
          'visibility',
          '范围',
          choices: {'private': '私人', 'collaborative': '协作'},
          initial: 'private',
        ),
    ],
    (b) async {
      if (caseId != null && x == null) {
        b['caseId'] = caseId;
      }
      await api.request(
        x == null ? 'POST' : 'PATCH',
        x == null ? path : '$path/${x['id']}',
        data: b,
      );
    },
    bottomSheet: bottomSheet,
    initial: ifPlan(x),
    note: '时间按设备本地时区填写。',
  );
}

Json ifPlan(Json? x) => {
  ...?x,
  if (x != null)
    for (final k in ['dueAt', 'startsAt', 'endsAt']) k: timeOf(x[k]),
};
Widget planTile(
  BuildContext c,
  JurionaApi api,
  Json x,
  bool event,
  VoidCallback reload, {
  DateTime? selectedDay,
}) {
  String displayTime(dynamic raw) {
    final text = timeOf(raw);
    if (selectedDay == null || !text.startsWith(day(selectedDay))) return text;
    return text.length > 10 ? text.substring(11) : '全天';
  }

  final start = displayTime(event ? x['startsAt'] ?? x['dueDate'] : x['dueAt']);
  final end = event && selectedDay != null ? displayTime(x['endsAt']) : '';
  return tile(
    c,
    x['title'],
    glyph: event ? calendarIcon : Glyphs.check,
    sub: join([
      end.isEmpty || end == start ? start : '$start – $end',
      statuses[x['status']],
      x['description'],
    ]),
    tap: () async {
      if (await planForm(c, api, event, x: x)) {
        reload();
      }
    },
  );
}

class Planner extends StatefulWidget {
  const Planner(this.api, {super.key, this.caseId, this.initialEvents = false});
  final JurionaApi api;
  final String? caseId;
  final bool initialEvents;
  @override
  State<Planner> createState() => _PlannerState();
}

class _PlannerState extends State<Planner> {
  late bool events = widget.initialEvents;
  DateTime month = _monthOf(DateTime.now());
  DateTime? selected;

  static DateTime _monthOf(DateTime date) => DateTime(date.year, date.month);

  void changeMonth(DateTime next) => setState(() {
    month = next;
    if (selected case final date? when _monthOf(date) != next) selected = null;
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: SegmentedControl<bool>(
          segments: const [(false, '待办'), (true, '日程')],
          value: events,
          onChanged: (v) => setState(() => events = v),
        ),
      ),
      Expanded(
        child: Remote(
          () => widget.api.items(events ? '/calendar-events' : '/tasks'),
          (c, data, reload) {
            final mode = events;
            final currentDay = selected;
            final label = mode ? '日程' : '待办';
            final glyph = mode ? calendarIcon : Glyphs.check;
            final records = [
              for (final row in data)
                if (widget.caseId == null || widget.caseId == row['caseId'])
                  _PlanRecord(row, mode),
            ]..sort(_PlanRecord.compare);
            final rows = currentDay == null
                ? records
                : records
                      .where((record) => record.includes(currentDay))
                      .toList();
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 596),
                child: page([
                  MonthView(
                    month: month,
                    selected: currentDay,
                    marker: glyph,
                    countOn: (date) =>
                        records.where((record) => record.includes(date)).length,
                    onDateChanged: (date) => setState(() => selected = date),
                    onMonthChanged: changeMonth,
                  ),
                  heading(
                    c,
                    currentDay == null
                        ? '全部$label'
                        : '${currentDay.month} 月 ${currentDay.day} 日 · $label',
                    TonalButton(
                      label: '新增$label',
                      glyph: plusIcon,
                      onPressed: () async {
                        if (await planForm(
                          c,
                          widget.api,
                          mode,
                          selectedDay: currentDay,
                          caseId: widget.caseId,
                        )) {
                          reload();
                        }
                      },
                    ),
                  ),
                  muted(c, '共 ${rows.length} 项'),
                  gap,
                  if (rows.isEmpty)
                    panel(
                      c,
                      muted(c, currentDay == null ? '暂无$label' : '这一天没有$label'),
                    ),
                  for (final record in rows)
                    planTile(
                      c,
                      widget.api,
                      record.row,
                      mode,
                      reload,
                      selectedDay: currentDay,
                    ),
                ]),
              ),
            );
          },
          key: ValueKey(events),
        ),
      ),
    ],
  );
}

class _PlanRecord {
  _PlanRecord(this.row, bool event)
    : start = DateTime.tryParse(
        '${event ? row['startsAt'] ?? row['dueDate'] : row['dueAt']}',
      )?.toLocal(),
      end = event ? DateTime.tryParse('${row['endsAt']}')?.toLocal() : null;

  final Json row;
  final DateTime? start, end;

  static int compare(_PlanRecord a, _PlanRecord b) {
    final first = a.start, second = b.start;
    if (first == null) return second == null ? 0 : 1;
    return second == null ? -1 : first.compareTo(second);
  }

  bool includes(DateTime date) {
    final startsAt = start;
    final tomorrow = DateTime(date.year, date.month, date.day + 1);
    if (startsAt == null || !startsAt.isBefore(tomorrow)) return false;
    // An event ending at midnight does not occupy the following day.
    return !startsAt.isBefore(date) || end?.isAfter(date) == true;
  }
}

class Library extends StatelessWidget {
  const Library(this.api, this.kind, {super.key, this.casePath});
  final JurionaApi api;
  final String kind;
  final String? casePath;
  @override
  Widget build(BuildContext context) {
    if (kind == 'laws') return _LawCatalog(api, casePath: casePath);
    final news = kind == 'news';
    return Lookup(
      news ? '筛选资讯' : '搜索文书模板',
      (q) => Remote(() => api.items('/$kind', news ? null : {'q': q}), (
        c,
        data,
        reload,
      ) {
        final rows = data.where(
          (x) => !news || join([x['title'], x['summary']]).contains(q),
        );
        return page([
          if (rows.isEmpty) muted(c, '暂无匹配内容'),
          for (final x in rows)
            tile(
              c,
              x['name'] ?? x['title'],
              glyph: lawIcon,
              sub: join([
                x['category'],
                x['description'],
                x['issuingAuthority'],
                x['documentNumber'],
                x['source'],
                timeOf(x['publishedAt']),
              ]),
              tap: () {
                if (news) {
                  showPage(
                    c,
                    '法律资讯',
                    page([
                      SelectableText(x['title']),
                      gap,
                      SelectableText(x['summary'] ?? ''),
                      source(c, x['originalUrl']),
                    ]),
                  );
                } else {
                  showPage(
                    c,
                    '文书模板',
                    Remote(
                      () => api.get('/templates/${x['id']}'),
                      (ctx, d, _) => page([
                        heading(ctx, d['name']),
                        TonalButton(
                          label: '编辑副本并存入案件',
                          onPressed: () => saveTemplate(ctx, api, d),
                        ),
                        gap,
                        SelectableText(d['content'] ?? ''),
                      ]),
                    ),
                  );
                }
              },
            ),
        ]);
      }),
    );
  }
}

Widget source(BuildContext c, dynamic s) {
  final url = Uri.tryParse('$s');
  if (url == null || !['http', 'https'].contains(url.scheme)) {
    return const SizedBox.shrink();
  }
  return TextButton(
    onPressed: () => guard(c, () async {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw const Failure('无法打开链接');
      }
    }),
    child: const Text('查看原文'),
  );
}

class Finance extends StatefulWidget {
  const Finance(this.api, {super.key});
  final JurionaApi api;
  @override
  State<Finance> createState() => _FinanceState();
}

class _FinanceState extends State<Finance> {
  JurionaApi get api => widget.api;
  final now = DateTime.now().toUtc();
  late Json filters = {
    'from': day(DateTime.utc(now.year, now.month)),
    'to': day(now),
    'currency': 'CNY',
  };
  int revision = 0;

  @override
  Widget build(BuildContext context) => Remote(
    () => (
      api.get('/finance/summary', filters),
      api.items('/financial-entries', filters),
    ).wait,
    (c, data, reload) {
      Future<void> entry([Json? x]) async {
        if (await financialEntryForm(
          c,
          api,
          x: x,
          currency: filters['currency'],
        )) {
          reload();
        }
      }

      final s = data.$1;
      return page([
        heading(
          c,
          '收支概览 · ${s['currency'] ?? filters['currency']}',
          TonalButton(
            label: '筛选',
            onPressed: () => edit(
              c,
              '收支筛选',
              const [
                Field('from', '开始日期', date: true, required: true),
                Field('to', '结束日期', date: true, required: true),
                Field('currency', '币种代码', required: true, hint: '如 CNY、USD'),
              ],
              (body) async {
                if ((body['from'] as String).compareTo(body['to']) > 0) {
                  throw const Failure('开始日期不能晚于结束日期');
                }
                body['currency'] = _currencyCode(body['currency']);
                if (mounted) {
                  setState(() {
                    filters = body;
                    revision++;
                  });
                }
              },
              initial: filters,
              submit: '应用筛选',
            ),
          ),
        ),
        muted(
          c,
          '${s['from'] ?? filters['from']} 至 ${s['to'] ?? filters['to']}',
        ),
        gap,
        panel(
          c,
          Text(
            '收入 ${s['income']}    支出 ${s['expense']}\n结余 ${s['balance']}',
            style: AppTextStyle.headline.of(c),
          ),
        ),
        heading(c, '流水', TonalButton(label: '记一笔', onPressed: entry)),
        if (data.$2.isEmpty) muted(c, '暂无流水'),
        for (final x in data.$2)
          tile(
            c,
            x['category'] == 'general' ? '一般流水' : x['category'],
            sub: join([x['occurredOn'], x['description']]),
            end: Text(
              '${x['entryType'] == 'income' ? '+' : '−'}${x['amount']} ${x['currency'] ?? filters['currency']}',
            ),
            tap: () => entry(x),
          ),
      ]);
    },
    key: ValueKey(revision),
  );
}

String _currencyCode(String value) {
  final code = value.trim().toUpperCase();
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
    throw const Failure('请输入三位币种代码，如 CNY');
  }
  return code;
}

Future<bool> financialEntryForm(
  BuildContext c,
  JurionaApi api, {
  Json? x,
  bool bottomSheet = false,
  String currency = 'CNY',
}) => edit(
  c,
  bottomSheet ? '新建流水' : '收支流水',
  [
    const Field(
      'entryType',
      '类型',
      choices: {'income': '收入', 'expense': '支出'},
      initial: 'income',
    ),
    const Field('amount', '金额', required: true),
    Field('currency', '币种代码', required: true, initial: currency),
    Field(
      'occurredOn',
      '交易日期',
      date: true,
      initial: day(DateTime.now()),
      required: true,
    ),
    const Field('category', '类别'),
    const Field('description', '说明'),
  ],
  (b) async {
    b['currency'] = _currencyCode(b['currency']);
    await api.request(
      x == null ? 'POST' : 'PATCH',
      x == null ? '/financial-entries' : '/financial-entries/${x['id']}',
      data: b,
    );
  },
  bottomSheet: bottomSheet,
  initial: x ?? {},
);
