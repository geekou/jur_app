part of '../application.dart';

const actions = {
  'create_case': '新建案件',
  'create_task': '新建待办',
  'create_event': '新建日程',
};
Future<void> propose(
  BuildContext c,
  JurionaApi api,
  String answer,
  String? caseId,
) async {
  final action = await showPage<String>(
    c,
    '选择提案类型',
    Builder(
      builder: (ctx) => page([
        for (final entry in actions.entries)
          tile(ctx, entry.value, tap: () => Navigator.pop(ctx, entry.key)),
      ]),
    ),
  );
  if (!c.mounted || action == null) return;
  final create = action == 'create_case';
  final saved = await edit(
    c,
    actions[action]!,
    [
      Field(
        'title',
        '标题',
        required: true,
        initial: String.fromCharCodes(
          answer.trim().split('\n').first.runes.take(48),
        ),
      ),
    ],
    (payload) async {
      await api.post('/ai/write-proposals', {
        'action': action,
        if (!create && caseId != null) 'caseId': caseId,
        'payload': payload,
      });
    },
    note:
        '确认时后端只写入标题。${create ? '案件将按咨询类、接案阶段创建。' : '请在日程待办中另行补充时间。'}\n\nAI 原文（仅供核对）：\n$answer',
    submit: '保存提案',
  );
  if (saved && c.mounted) await showPage(c, '写入提案', Proposals(api));
}

class Proposals extends StatelessWidget {
  const Proposals(this.api, {super.key});
  final JurionaApi api;
  @override
  Widget build(BuildContext context) => Remote(
    () => api.items('/ai/write-proposals'),
    (c, rows, reload) => page([
      heading(c, '待律师复核', icon(refreshIcon, '刷新提案', reload)),
      if (rows.isEmpty) muted(c, '暂无提案'),
      for (final x in rows)
        tile(
          c,
          actions[x['action']] ?? '提案',
          sub: join([
            x['payload']?['title'],
            {
              'pending': '待确认',
              'expired': '已过期',
              'confirmed': '已写入',
              'rejected': '已拒绝',
            }[x['status']],
            timeOf(x['expiresAt']),
          ]),
          tap: () async {
            final done = await showPage<bool>(
              c,
              '核对提案',
              Builder(
                builder: (ctx) => page([
                  heading(ctx, actions[x['action']] ?? '未知操作'),
                  if (x['caseId'] != null)
                    SelectableText('关联案件：${x['caseId']}'),
                  Text('到期：${timeOf(x['expiresAt'])}'),
                  gap,
                  panel(
                    ctx,
                    SelectableText(
                      '将写入标题：${x['payload']?['title'] ?? ''}\n后端仅采用标题，其他字段请在创建后填写。\n\n提案原文：\n${const JsonEncoder.withIndent('  ').convert(x['payload'])}',
                    ),
                  ),
                  gap,
                  muted(ctx, '来源：${jsonEncode(x['sourceScope'])}'),
                  gap,
                  if (x['status'] == 'pending' &&
                      actions.containsKey(x['action']) &&
                      DateTime.parse(x['expiresAt']).isAfter(DateTime.now()))
                    CommitButton('复核并写入', () async {
                      if (!await confirm(
                            ctx,
                            '确认写入？',
                            '将按以上内容执行「${actions[x['action']]}」。',
                            action: '确认写入',
                          ) ||
                          !ctx.mounted) {
                        return;
                      }
                      await api.post('/ai/write-proposals/${x['id']}/confirm', {
                        'version': x['version'],
                      });
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    }),
                ]),
              ),
            );
            reload();
            if (done == true && c.mounted) await notify(c, '提案已写入');
          },
        ),
    ]),
  );
}

class CommitButton extends StatefulWidget {
  const CommitButton(this.label, this.action, {super.key});
  final String label;
  final Future<void> Function() action;
  @override
  State<CommitButton> createState() => _CommitState();
}

class _CommitState extends State<CommitButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy
        ? null
        : () async {
            setState(() => busy = true);
            try {
              await guard(context, widget.action);
            } finally {
              if (mounted) setState(() => busy = false);
            }
          },
    child: busy ? const ActivityIndicator() : Text(widget.label),
  );
}

class TaskProgress extends StatefulWidget {
  const TaskProgress(this.api, this.path, {super.key, this.audio = false});
  final JurionaApi api;
  final String path;
  final bool audio;
  @override
  State<TaskProgress> createState() => _ProgressState();
}

class _ProgressState extends State<TaskProgress> {
  Timer? timer;
  Json? data;
  String? error;
  int tries = 0;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    timer?.cancel();
    loading = true;
    try {
      final result = await widget.api.get(widget.path);
      if (!mounted) return;
      data = result;
      error = null;
      if (['queued', 'running'].contains(result['status']) && tries < 28) {
        timer = Timer(
          Duration(milliseconds: math.min(5000, 500 << math.min(tries++, 4))),
          load,
        );
      }
    } catch (e) {
      data = null;
      error = explain(e);
    } finally {
      loading = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    final d = data;
    final status = d?['status'];
    final result = d?['result'];
    final text = widget.audio
        ? (d?['transcript'])
        : result is Map
        ? result['text'] ?? result['content'] ?? jsonEncode(result)
        : result;
    return page([
      heading(
        c,
        error ??
            ({
                  'queued': '排队中',
                  'running': '处理中',
                  'completed': '已完成',
                  'failed': '处理失败',
                }[status] ??
                '正在查询'),
        icon(refreshIcon, '刷新状态', load),
      ),
      muted(c, '任务编号：${widget.path.split('/').last}'),
      gap,
      if (status == 'failed') Text(d?['errorMessage'] ?? '任务未成功'),
      if (status == 'completed') ...[
        panel(c, SelectableText(text?.toString() ?? '')),
        gap,
        if (widget.audio) ...[
          TonalButton(
            label: '校对转写',
            onPressed: () async {
              if (await edit(
                c,
                '校对转写',
                [
                  Field(
                    'transcript',
                    '转写内容',
                    lines: 12,
                    required: true,
                    initial: text ?? '',
                  ),
                ],
                (b) async {
                  await widget.api.request('PATCH', widget.path, data: b);
                },
              )) {
                load();
              }
            },
          ),
          gap,
          CommitButton('保存到案件事项', () async {
            final target =
                d?['caseId'] ??
                await showPage<String>(
                  c,
                  '选择案件',
                  Lookup(
                    '搜索案件',
                    (q) => Remote(
                      () => widget.api.items('/cases', {'q': q}),
                      (ctx, rows, _) => page([
                        for (final row in rows)
                          if (row['isOwner'] == true)
                            caseTile(
                              ctx,
                              row,
                              () => Navigator.pop(ctx, row['id']),
                            ),
                      ]),
                    ),
                  ),
                );
            if (target == null || !c.mounted) return;
            final info = await widget.api.get('/cases/$target');
            if (!c.mounted ||
                !await confirm(c, '确认保存？', '转写内容将写入「${info['title']}」的办理事项。')) {
              return;
            }
            await widget.api.post('${widget.path}/save', {'caseId': target});
            if (c.mounted) await notify(c, '已保存至案件事项');
          }),
        ],
      ],
    ]);
  }
}

class Recordings extends StatelessWidget {
  const Recordings(this.api, {super.key});
  final JurionaApi api;
  @override
  Widget build(BuildContext context) =>
      Remote(() => api.items('/transcriptions'), (c, rows, reload) {
        Future<void> open(String id) async {
          await showPage(
            c,
            '转写结果',
            TaskProgress(api, '/transcriptions/$id', audio: true),
          );
          reload();
        }

        return page([
          CommitButton('选择录音', () async {
            final file = await openFile();
            if (file == null || !c.mounted) return;
            if (!RegExp(
                  r'\.(wav|ogg|opus)$',
                  caseSensitive: false,
                ).hasMatch(file.name) ||
                await file.length() > 8 * 1024 * 1024) {
              throw const Failure('请选择不超过 8 MiB 的 WAV 或 Ogg Opus 文件');
            }
            if (!c.mounted ||
                !await confirm(
                  c,
                  '授权外发录音？',
                  '${file.name} 将通过后端发往 DeepSeek 进行转写。请确认已取得授权。',
                  action: '授权转写',
                ) ||
                !c.mounted) {
              return;
            }
            final x = await api.request(
              'POST',
              '/transcriptions',
              data: FormData.fromMap({
                'confirmed': 'true',
                'file': await MultipartFile.fromFile(
                  file.path,
                  filename: file.name,
                ),
              }),
            );
            if (c.mounted) await open(x['id']);
          }),
          gap,
          muted(c, '支持 WAV 和 Ogg Opus，最大 8 MiB。'),
          heading(c, '转写记录', icon(refreshIcon, '刷新', reload)),
          for (final x in rows)
            tile(
              c,
              timeOf(x['createdAt']),
              sub: join([x['status'], x['transcript']]),
              tap: () => open(x['id']),
            ),
        ]);
      });
}
