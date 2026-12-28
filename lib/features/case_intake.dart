part of '../application.dart';

const _caseCategories = {
  'civil': '民事',
  'criminal': '刑事',
  'administrative': '行政',
  'arbitration': '仲裁',
  'non_litigation': '非诉',
  'other': '其他',
};
const _caseProceedings = {
  'first_instance': '一审',
  'second_instance': '二审',
  'retrial': '再审',
  'enforcement': '执行',
  'special_procedure': '特别程序',
  'arbitration': '仲裁',
  'non_litigation': '非诉',
  'other': '其他',
};
const _partyRoles = {
  'plaintiff': '原告',
  'defendant': '被告',
  'third_party': '第三人',
  'applicant': '申请人',
  'respondent': '被申请人',
  'appellant': '上诉人',
  'appellee': '被上诉人',
  'enforcement_applicant': '申请执行人',
  'person_subject_to_enforcement': '被执行人',
  'criminal_defendant': '被告人',
  'victim': '被害人',
  'other': '其他',
};

List<Json> _jsonRows(Object? value) =>
    value is List ? value.whereType<Json>().toList() : [];

Map<String, String> _optionLabels(Object? value, Map<String, String> fallback) {
  final rows = _jsonRows(value);
  return rows.isEmpty
      ? fallback
      : {
          for (final row in rows)
            if (row['value'] is String && row['label'] is String)
              row['value']: row['label'],
        };
}

const _caseExtraFields = <Field>[
  Field('caseNumber', '内部编号'),
  Field('courtCaseNumber', '法院案号'),
  Field('engagementDate', '委托日期', date: true, section: '委托信息'),
  Field('representationSide', '代理方'),
  Field('representationAuthority', '代理权限', lines: 2),
  Field('courtName', '法院', section: '法院及联系人'),
  Field('courtDivision', '法庭／审判庭'),
  Field('courtAddress', '法院地址'),
  Field('judgeName', '法官姓名'),
  Field('judgePhone', '法官电话'),
  Field('clerkName', '书记员姓名'),
  Field('clerkPhone', '书记员电话'),
  Field('intakeDate', '收案日期', date: true, section: '日期与期限'),
  Field('filingDate', '立案日期', date: true),
  Field('hearingAt', '开庭时间', instant: true),
  Field('limitationDate', '诉讼时效届满日', date: true),
  Field('facts', '基本案情', lines: 4, section: '案情及对方律师'),
  Field('claims', '诉讼请求', lines: 3),
  Field('disputeIssues', '争议焦点', lines: 3),
  Field('opposingLawyerName', '对方律师'),
  Field('opposingLawFirm', '对方律所'),
  Field('opposingLawyerPhone', '对方律师电话'),
];

Future<Json?> _pickOwnedClient(BuildContext c, JurionaApi api) =>
    showPage<Json>(
      c,
      '选择已有客户',
      Lookup(
        '搜索客户姓名、电话或邮箱',
        (query) => Remote(
          () => api.items('/clients', {'q': query}),
          (ctx, rows, _) => page([
            if (rows.isEmpty) muted(ctx, '没有匹配的客户'),
            for (final row in rows)
              tile(
                ctx,
                row['name'],
                glyph: personIcon,
                sub: join([row['phone'], row['email']]),
                tap: () => Navigator.pop(ctx, row),
              ),
          ]),
        ),
      ),
    );

Future<Json?> _partyDraft(
  BuildContext c,
  JurionaApi api,
  Map<String, String> roles, {
  Json? row,
  bool caseClient = false,
  Future<void> Function(Json)? submit,
}) async {
  Json? result;
  String? linked = row?['clientId'] as String?;
  var useCaseClient = row?['useCaseClient'] == true;
  var linkName = linked == null ? '' : '已关联客户';
  final existing = row?['necessaryData'];
  final saved = await edit(
    c,
    row == null ? '添加当事人' : '编辑当事人',
    [
      const Field('name', '姓名或名称', required: true),
      Field('partyRole', '诉讼地位', required: true, suggestions: roles),
      const Field('necessaryData', '必要资料', lines: 3, hint: '联系方式或其他必要信息'),
    ],
    (body) async {
      final note = body.remove('necessaryData');
      final draft = <String, dynamic>{
        ...body,
        if (useCaseClient) 'useCaseClient': true else 'clientId': ?linked,
        if (note != null)
          'necessaryData': {...?existing as Map?, 'notes': note},
      };
      await submit?.call(draft);
      result = draft;
    },
    initial: {
      ...?row,
      if (existing is Map && existing['notes'] is String)
        'necessaryData': existing['notes']
      else if (existing != null)
        'necessaryData': '',
    },
    extra: (_) => StatefulBuilder(
      builder: (ctx, update) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          TonalButton(
            label: linkName.isEmpty ? '关联已有客户' : linkName,
            onPressed: () async {
              final client = await _pickOwnedClient(ctx, api);
              if (client != null && ctx.mounted) {
                update(() {
                  linked = client['id'];
                  linkName = client['name'];
                  useCaseClient = false;
                });
              }
            },
          ),
          if (caseClient)
            TonalButton(
              label: useCaseClient ? '已选本案委托客户' : '使用本案委托客户',
              onPressed: () => update(() {
                useCaseClient = !useCaseClient;
                linked = null;
                linkName = '';
              }),
            ),
        ],
      ),
    ),
  );
  return saved ? result : null;
}

Future<bool> caseForm(
  BuildContext c,
  JurionaApi api, {
  Json? x,
  bool bottomSheet = false,
}) async {
  Json options;
  try {
    options = await api.get('/cases/options');
  } catch (e) {
    if (e is! DioException || e.response?.statusCode != 404) {
      if (c.mounted) await notify(c, explain(e));
      return false;
    }
    options = {};
  }
  if (!c.mounted) return false;
  final categories = _optionLabels(options['categories'], _caseCategories);
  final proceedings = _optionLabels(
    options['proceedingTypes'],
    _caseProceedings,
  );
  final roles = _optionLabels(options['partyRoles'], _partyRoles);
  final causes = (options['causes'] as List? ?? const []).whereType<String>();
  final creating = x == null;
  final originalClient = x?['clientId'] as String?;
  String? client = originalClient;
  String? clientName;
  Json? newClient;
  final parties = <Json>[];
  return edit(
    c,
    creating ? '新建案件' : '编辑案件',
    [
      const Field('title', '案件名称', required: true),
      Field(
        'cause',
        '案由',
        suggestions: {for (final item in causes) item: item},
      ),
      const Field(
        'businessType',
        '业务类型',
        choices: kinds,
        initial: 'litigation',
      ),
      const Field('stage', '阶段', choices: stages, initial: 'intake'),
      Field('caseCategory', '案件分类', choices: {'': '未指定', ...categories}),
      Field('proceedingType', '审理程序', choices: {'': '未指定', ...proceedings}),
      ..._caseExtraFields,
      const Field('privateNotes', '私人备注', lines: 4),
    ],
    (body) async {
      if (newClient != null) {
        body['newClient'] = newClient;
      } else if (client != originalClient) {
        body['clientId'] = client;
      }
      if (creating && parties.isNotEmpty) {
        if (client == null &&
            newClient == null &&
            parties.any((row) => row['useCaseClient'] == true)) {
          throw const Failure('请为使用本案委托客户的当事人选择客户，或编辑该当事人');
        }
        body['parties'] = parties;
      }
      await api.request(
        creating ? 'POST' : 'PATCH',
        creating ? '/cases' : '/cases/${x['id']}',
        data: body,
      );
    },
    bottomSheet: bottomSheet,
    initial: {
      ...?x,
      if (x?['hearingAt'] != null) 'hearingAt': timeOf(x!['hearingAt']),
    },
    extra: (_) => StatefulBuilder(
      builder: (ctx, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(ctx, '委托客户'),
          if (newClient != null)
            Text('保存时新建：${newClient!['name']}')
          else if (client == null)
            muted(ctx, '未关联客户')
          else if (clientName != null)
            Text(clientName!)
          else
            Remote(
              () => api.get('/clients/$client'),
              (context, row, _) => Text('${row['name'] ?? '已关联客户'}'),
              key: ValueKey(client),
            ),
          gap,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TonalButton(
                label: '选择已有客户',
                onPressed: () async {
                  final choice = await _pickOwnedClient(ctx, api);
                  if (choice != null && ctx.mounted) {
                    update(() {
                      client = choice['id'];
                      clientName = choice['name'];
                      newClient = null;
                    });
                  }
                },
              ),
              TonalButton(
                label: '随案件新建客户',
                onPressed: () async {
                  Json? draft;
                  if (await edit(
                        ctx,
                        '随案件新建客户',
                        _clientFields,
                        (body) async => draft = body,
                        initial: newClient ?? {},
                        submit: '使用此客户',
                      ) &&
                      ctx.mounted) {
                    update(() {
                      client = null;
                      clientName = null;
                      newClient = draft;
                    });
                  }
                },
              ),
              if (client != null || newClient != null)
                TextButton(
                  onPressed: () => update(() {
                    client = null;
                    clientName = null;
                    newClient = null;
                  }),
                  child: const Text('清除客户'),
                ),
            ],
          ),
          if (creating) ...[
            heading(
              ctx,
              '当事人',
              TonalButton(
                label: '添加当事人',
                glyph: plusIcon,
                onPressed: () async {
                  final row = await _partyDraft(
                    ctx,
                    api,
                    roles,
                    caseClient: client != null || newClient != null,
                  );
                  if (row != null && ctx.mounted) {
                    update(() => parties.add(row));
                  }
                },
              ),
            ),
            for (final row in parties)
              tile(
                ctx,
                row['name'],
                sub: join([
                  roles[row['partyRole']] ?? row['partyRole'],
                  if (row['useCaseClient'] == true) '本案委托客户',
                ]),
                tap: () async {
                  final edited = await _partyDraft(
                    ctx,
                    api,
                    roles,
                    row: row,
                    caseClient: client != null || newClient != null,
                  );
                  if (edited != null && ctx.mounted) {
                    update(() => parties[parties.indexOf(row)] = edited);
                  }
                },
                end: icon(
                  Glyphs.close,
                  '移除此当事人',
                  () => update(() => parties.remove(row)),
                ),
              ),
          ],
        ],
      ),
    ),
  );
}

List<Widget> _caseDetails(BuildContext c, Json row, bool owner) {
  final fields = [
    const Field('cause', '案由'),
    const Field('caseCategory', '案件分类'),
    const Field('proceedingType', '审理程序'),
    ..._caseExtraFields,
    if (owner) const Field('privateNotes', '私人备注'),
  ];
  final values = [
    for (final field in fields)
      if (row[field.id] case final Object value
          when value.toString().isNotEmpty)
        '${field.label}：${field.date || field.instant ? timeOf(value) : _caseCategories[value] ?? _caseProceedings[value] ?? value}',
  ];
  return [if (values.isNotEmpty) panel(c, SelectableText(values.join('\n')))];
}

class _CaseStatistics extends StatefulWidget {
  const _CaseStatistics(this.api);
  final JurionaApi api;

  @override
  State<_CaseStatistics> createState() => _CaseStatisticsState();
}

class _CaseStatisticsState extends State<_CaseStatistics> {
  final now = DateTime.now().toUtc().add(const Duration(hours: 8));
  late int year = now.year;

  @override
  Widget build(BuildContext context) => Remote(
    () => (
      widget.api.get('/cases/statistics', {'year': year}),
      widget.api.get('/cases/statistics', {'year': year - 1}),
    ).wait,
    (c, data, _) {
      final yearly = {
        for (final row in _jsonRows(data.$1['yearly']))
          row['year'] as int: row['count'] as int,
      };
      final monthly = {
        for (final row in _jsonRows(data.$1['monthly']))
          row['month'] as int: row['count'] as int,
      };
      final prior = {
        for (final row in _jsonRows(data.$2['monthly']))
          row['month'] as int: row['count'] as int,
      };
      final years = {...yearly.keys, now.year, year}.toList()
        ..sort((a, b) => b.compareTo(a));
      final peak = monthly.values.fold<int>(1, math.max);
      String delta(int value) => value > 0 ? '+$value' : '$value';
      return page([
        heading(
          c,
          '$year 年新增案件',
          PopupAnchor(
            targetBuilder: (open) =>
                TonalButton(label: '选择年份', onPressed: open),
            popupBuilder: (_) => PopupMenu(
              items: [
                for (final value in years)
                  PopupMenuItem(
                    label: '$value 年',
                    checked: value == year,
                    onPressed: () => setState(() => year = value),
                  ),
              ],
            ),
          ),
        ),
        panel(
          c,
          Text(
            '${yearly[year] ?? 0} 件  ·  较上年 ${delta((yearly[year] ?? 0) - (yearly[year - 1] ?? 0))}',
            style: AppTextStyle.title3.of(c),
          ),
        ),
        gap,
        muted(c, '按北京时间的系统创建日期统计，含本人主办和当前协作案件。增减以件数显示；当前月份及年份尚未结束。'),
        heading(c, '按月统计'),
        panel(
          c,
          Column(
            spacing: 12,
            children: [
              for (var month = 1; month <= 12; month++)
                Row(
                  spacing: 10,
                  children: [
                    SizedBox(
                      width: 46,
                      child: Text('$month 月', overflow: TextOverflow.ellipsis),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          LinearProgressIndicator(
                            value: (monthly[month] ?? 0) / peak,
                          ),
                          if (year != now.year || month <= now.month)
                            muted(
                              c,
                              '环比 ${delta((monthly[month] ?? 0) - (month == 1 ? prior[12] ?? 0 : monthly[month - 1] ?? 0))} · 同比 ${delta((monthly[month] ?? 0) - (prior[month] ?? 0))}',
                            ),
                        ],
                      ),
                    ),
                    Text('${monthly[month] ?? 0} 件'),
                  ],
                ),
            ],
          ),
        ),
        heading(c, '历年统计'),
        for (final value in years)
          tile(
            c,
            '$value 年',
            end: Text('${yearly[value] ?? 0} 件'),
            tap: () => setState(() => year = value),
          ),
      ]);
    },
    key: ValueKey(year),
  );
}
