part of '../application.dart';

Future<bool> clientForm(
  BuildContext c,
  JurionaApi api, {
  Json? x,
  bool bottomSheet = false,
}) => edit(
  c,
  x == null ? '新建客户' : '客户档案',
  const [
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
  ],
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
    (q) => Remote(() => api.items('/clients'), (c, data, reload) {
      final rows = data.where(
        (x) =>
            join([x['name'], x['phone'], x['email']])
                .toLowerCase()
                .contains(q.toLowerCase()),
      );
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
              if (await clientForm(c, api, x: x)) {
                reload();
              }
            },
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
    final news = kind == 'news', laws = kind == 'laws';
    return Lookup(
      news
          ? '筛选资讯'
          : laws
          ? '搜索法律法规'
          : '搜索文书模板',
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
                if (casePath != null) {
                  guard(c, () async {
                    if (await confirm(c, '关联到案件', x['title'])) {
                      await api.post(casePath!, {'legalDocumentId': x['id']});
                      if (c.mounted) {
                        Navigator.pop(c);
                      }
                    }
                  });
                } else if (laws) {
                  readLaw(c, api, x['id']);
                } else if (news) {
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

void readLaw(BuildContext c, JurionaApi api, String id) => showPage(
  c,
  '法规详情',
  Remote(
    () => api.get('/laws/$id'),
    (ctx, d, _) => page([
      heading(ctx, d['title']),
      muted(
        ctx,
        join([d['issuingAuthority'], d['documentNumber'], d['validityStatus']]),
      ),
      source(ctx, d['sourceUrl']),
      SelectableText(d['summary'] ?? ''),
      for (final a in d['articles'] ?? []) ...[
        heading(ctx, join([a['articleNumber'], a['heading']])),
        SelectableText(a['content'] ?? ''),
      ],
    ]),
  ),
);

class Finance extends StatelessWidget {
  const Finance(this.api, {super.key});
  final JurionaApi api;
  @override
  Widget build(BuildContext context) => Remote(
    () => (
      api.get('/finance/summary'),
      api.items('/financial-entries'),
      api.items('/bills'),
    ).wait,
    (c, data, reload) {
      Future<void> entry([Json? x]) async {
        if (await financialEntryForm(c, api, x: x)) {
          reload();
        }
      }

      final s = data.$1;
      return page([
        heading(c, '收支概览 · CNY'),
        muted(c, '${s['from']} 至 ${s['to']} · UTC'),
        gap,
        panel(
          c,
          Text(
            '收入 ${s['income']}    支出 ${s['expense']}\n结余 ${s['balance']}',
            style: AppTextStyle.headline.of(c),
          ),
        ),
        heading(
          c,
          '账单',
          TonalButton(
            label: '新建账单',
            onPressed: () async {
              if (await edit(
                c,
                '新建账单',
                const [
                  Field('billNumber', '账单编号', required: true),
                  Field('dueOn', '到期日', date: true),
                  Field('notes', '备注'),
                ],
                (b) async {
                  await api.post('/bills', b);
                },
              )) {
                reload();
              }
            },
          ),
        ),
        if (data.$3.isEmpty) muted(c, '暂无账单'),
        for (final x in data.$3)
          tile(
            c,
            x['billNumber'],
            sub: '未收 ${x['outstandingAmount']} ${x['currency']}',
            tap: () async {
              await showPage(c, '账单明细', Bill(api, x['id']));
              reload();
            },
          ),
        heading(c, '流水', TonalButton(label: '记一笔', onPressed: entry)),
        if (data.$2.isEmpty) muted(c, '暂无流水'),
        for (final x in data.$2)
          tile(
            c,
            x['category'],
            sub: join([x['occurredOn'], x['description']]),
            end: Text(
              '${x['entryType'] == 'income' ? '+' : '−'}${x['amount']}',
            ),
            tap: () => entry(x),
          ),
      ]);
    },
  );
}

Future<bool> financialEntryForm(
  BuildContext c,
  JurionaApi api, {
  Json? x,
  bool bottomSheet = false,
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
    await api.request(
      x == null ? 'POST' : 'PATCH',
      x == null ? '/financial-entries' : '/financial-entries/${x['id']}',
      data: b,
    );
  },
  bottomSheet: bottomSheet,
  initial: x ?? {},
);

class Bill extends StatelessWidget {
  const Bill(this.api, this.id, {super.key});
  final JurionaApi api;
  final String id;
  @override
  Widget build(BuildContext context) {
    final path = '/bills/$id';
    return Remote(
      () => (
        api.get(path),
        api.items('$path/items'),
        api.items('$path/payments'),
      ).wait,
      (c, data, reload) {
        final b = data.$1;
        return page([
          heading(c, b['billNumber']),
          Text(
            '合计 ${b['totalAmount']}   已收 ${b['paidAmount']}   未收 ${b['outstandingAmount']}',
          ),
          gap,
          if (b['status'] == 'draft')
            TonalButton(
              label: '确认出账',
              onPressed: () => guard(c, () async {
                await api.request('PATCH', path, data: {'status': 'issued'});
                reload();
              }),
            ),
          for (final pay in [false, true]) ...[
            heading(
              c,
              pay ? '付款记录' : '账单条目',
              TonalButton(
                label: pay ? '登记收款' : '添加条目',
                onPressed: () async {
                  if (await edit(
                    c,
                    pay ? '登记收款' : '添加条目',
                    pay
                        ? [
                            const Field('amount', '付款金额', required: true),
                            Field(
                              'paidOn',
                              '付款日期',
                              date: true,
                              initial: day(DateTime.now()),
                              required: true,
                            ),
                            const Field('note', '备注'),
                          ]
                        : const [
                            Field('description', '项目说明', required: true),
                            Field(
                              'quantity',
                              '数量',
                              initial: '1',
                              required: true,
                            ),
                            Field('unitAmount', '单价', required: true),
                          ],
                    (v) async {
                      await api.post('$path/${pay ? 'payments' : 'items'}', v);
                    },
                  )) {
                    reload();
                  }
                },
              ),
            ),
            for (final x in pay ? data.$3 : data.$2)
              tile(
                c,
                x['description'] ?? x['paidOn'],
                sub: join([
                  if (!pay) "${x['quantity']} × ${x['unitAmount']}",
                  x['note'],
                  "${x['amount']} ${b['currency']}",
                ]),
                tap: pay || b['status'] == 'void'
                    ? null
                    : () async {
                        if (await edit(
                          c,
                          '编辑条目',
                          const [
                            Field('description', '说明', required: true),
                            Field('quantity', '数量', required: true),
                            Field('unitAmount', '单价', required: true),
                          ],
                          (v) async {
                            await api.request(
                              'PATCH',
                              '$path/items/${x['id']}',
                              data: v,
                            );
                          },
                          initial: x,
                        )) {
                          reload();
                        }
                      },
                end: b['status'] == 'void'
                    ? const SizedBox.shrink()
                    : TextButton(
                        onPressed: () => guard(c, () async {
                          if (!await confirm(
                                c,
                                pay ? '撤销付款记录？' : '删除账单条目？',
                                join([
                                  x['description'] ?? x['paidOn'],
                                  x['amount'],
                                  b['currency'],
                                  if (pay) '仅撤销记录，不执行退款',
                                ]),
                                action: pay ? '撤销' : '删除',
                                danger: true,
                              ) ||
                              !c.mounted) {
                            return;
                          }
                          await api.request(
                            'DELETE',
                            "$path/${pay ? 'payments' : 'items'}/${x['id']}",
                          );
                          reload();
                        }),
                        child: Text(pay ? '撤销' : '删除'),
                      ),
              ),
          ],
        ]);
      },
    );
  }
}
