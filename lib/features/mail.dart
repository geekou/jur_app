part of '../application.dart';

class Mailbox extends StatefulWidget {
  const Mailbox(this.api, {super.key});
  final JurionaApi api;
  @override
  State<Mailbox> createState() => _MailboxState();
}

class _MailboxState extends State<Mailbox> {
  bool drafts = false;
  int revision = 0;
  JurionaApi get api => widget.api;
  void refresh() {
    if (mounted) setState(() => revision++);
  }

  Future<void> compose([Json? existing]) async {
    final saved = await edit(
      context,
      existing == null ? '写邮件' : '编辑草稿',
      const [
        Field('to', '收件人', required: true, hint: '多个邮箱用逗号分隔'),
        Field('cc', '抄送', hint: '可选'),
        Field('subject', '主题', required: true),
        Field('body', '正文', lines: 7, required: true),
      ],
      (body) async {
        final to = recipients(body['to']);
        if (to.isEmpty) throw const Failure('请填写收件人');
        await api.request(
          existing == null ? 'POST' : 'PATCH',
          existing == null ? '/mail/drafts' : '/mail/drafts/${existing['id']}',
          data: {...body, 'to': to, 'cc': recipients(body['cc'])},
        );
      },
      initial: {
        ...?existing,
        'to': addresses(existing?['to']),
        'cc': addresses(existing?['cc']),
      },
      note: '保存后可在草稿中添加案件材料，核对后再发送。',
      submit: '保存草稿',
    );
    if (saved && mounted) {
      setState(() {
        drafts = true;
        revision++;
      });
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => Remote(() => api.get('/me/mail-profile'), (c, x, reload) {
    if (x['configured'] != true) {
      return page([
        heading(c, '尚未绑定邮箱'),
        tile(
          c,
          '前往设置',
          tap: () async {
            await showPage(c, '设置', Settings(api));
            reload();
          },
        ),
      ]);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  x['email'] ?? '我的邮箱',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              icon(refreshIcon, '刷新邮箱', refresh),
              TonalButton(label: '写邮件', onPressed: compose),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: SegmentedControl<bool>(
            segments: const [(false, '收件箱'), (true, '草稿与发送')],
            value: drafts,
            onChanged: (v) => setState(() => drafts = v),
          ),
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey((revision, drafts)),
            child: drafts
                ? Remote(
                    () => api.items('/mail/drafts'),
                    (ctx, rows, _) => page([
                      if (rows.isEmpty) muted(ctx, '暂无草稿或发送记录'),
                      for (final m in rows)
                        tile(
                          ctx,
                          (m['subject'] ?? '').toString().isEmpty
                              ? '无主题'
                              : m['subject'],
                          sub: join([
                            addresses(m['to']),
                            timeOf(m['updatedAt']),
                          ]),
                          end: muted(ctx, mailStates[m['status']] ?? '未知'),
                          tap: () async {
                            await showPage(
                              ctx,
                              '邮件详情',
                              DraftDetail(
                                api,
                                m,
                                x['email'] ?? '',
                                () => compose(m),
                              ),
                            );
                            refresh();
                          },
                        ),
                    ]),
                  )
                : Remote(
                    () => api.items('/mail/messages'),
                    (ctx, rows, refresh) => page([
                      if (rows.isEmpty) muted(ctx, '暂无邮件'),
                      for (final m in rows)
                        tile(
                          ctx,
                          m['subject'] ?? '',
                          sub: join([...(m['from'] ?? []), timeOf(m['date'])]),
                          tap: () => showPage(
                            ctx,
                            '邮件详情',
                            Remote(
                              () => api.get('/mail/messages/${m['sequence']}'),
                              (cc, d, _) => page([
                                heading(cc, d['subject'] ?? ''),
                                muted(cc, join(d['from'] ?? [])),
                                gap,
                                SelectableText(d['body'] ?? ''),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                  ),
          ),
        ),
      ],
    );
  });
}

class DraftDetail extends StatefulWidget {
  const DraftDetail(
    this.api,
    this.draft,
    this.sender,
    this.editDraft, {
    super.key,
  });
  final JurionaApi api;
  final Json draft;
  final String sender;
  final Future<void> Function() editDraft;
  @override
  State<DraftDetail> createState() => _DraftDetailState();
}

class _DraftDetailState extends State<DraftDetail> {
  bool busy = false;
  final added = <String, String>{};
  String? size;
  Json get draft => widget.draft;
  JurionaApi get api => widget.api;
  Future<void> attach() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final linked = draft['caseId'];
      final id =
          linked ??
          await showPage<String>(
            context,
            '选择材料所属案件',
            Lookup(
              '搜索案件',
              (q) => Remote(
                () => api.items('/cases', {'q': q}),
                (c, rows, _) => page([
                  if (rows.isEmpty) muted(c, '暂无匹配案件'),
                  for (final row in rows)
                    caseTile(c, row, () => Navigator.pop(c, row['id'])),
                ]),
              ),
            ),
          );
      if (id == null || !mounted) return;
      final user = apiUser(context)['id'] as String;
      final chosen = await showPage<Json>(
        context,
        '选择案件材料',
        Remote(
          () => (api.get('/cases/$id'), api.items('/cases/$id/documents')).wait,
          (c, data, _) {
            final rows = data.$2.where(
              (row) =>
                  attachmentCandidate(row, user, data.$1['ownerId'] == user),
            );
            return page([
              heading(c, data.$1['title']),
              muted(c, '仅显示扫描通过的材料。服务端会再次检查下载权限。'),
              gap,
              if (rows.isEmpty) muted(c, '没有可添加的材料'),
              for (final row in rows)
                tile(
                  c,
                  row['title'],
                  sub: join([
                    row['latestVersion']['filename'],
                    '版本 ${row['latestVersion']['versionNumber']}',
                  ]),
                  tap: () => Navigator.pop(c, row),
                ),
            ]);
          },
        ),
      );
      if (chosen == null || !mounted) return;
      final version = chosen['latestVersion'] as Json;
      final name = '${version['filename']} · v${version['versionNumber']}';
      if (!await confirm(
            context,
            '添加附件？',
            '$name\n服务端暂不支持移除附件。需要更换时请另建草稿。',
            action: '添加',
          ) ||
          !mounted) {
        return;
      }
      final result = await api.post('/mail/drafts/${draft['id']}/attachments', {
        'documentVersionId': version['id'],
      });
      if (!mounted) return;
      added[version['id']] = name;
      size =
          '附件合计 ${result['attachmentBytes']} / ${result['attachmentLimitBytes']} 字节';
    } catch (e) {
      if (mounted) await notify(context, explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    if (busy) return;
    final resolve = draft['status'] == 'sent_unknown';
    final summary =
        '发件人：${widget.sender}\n收件人：${addresses(draft['to'])}\n抄送：${addresses(draft['cc'])}\n主题：${draft['subject']}';
    if (!await confirm(
          context,
          resolve ? '确认已发送？' : '确认发送邮件？',
          resolve
              ? '请先在邮箱服务商处核实。此操作仅标记为已发送。\n$summary'
              : '$summary\n本次添加：${added.isEmpty ? '无' : added.values.join('、')}\n服务器未返回完整附件清单。如无法确认既有附件，请取消并另建草稿。',
          action: resolve ? '已核实' : '发送',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    String message;
    try {
      final status = await submitDraft(api, draft);
      message = status == 'sent'
          ? (resolve ? '已更新发送状态' : '邮件已提交')
          : '发送结果待核实，请检查邮箱，避免重复发送。';
    } catch (e) {
      message = '${explain(e)}\n请刷新记录并核实邮箱后再操作。';
    }
    if (!mounted) return;
    await notify(context, message);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    final status = draft['status'];
    return PopScope(
      canPop: !busy,
      child: page([
        heading(c, draft['subject'] ?? '无主题'),
        muted(c, mailStates[status] ?? '未知'),
        gap,
        panel(
          c,
          SelectableText(
            '收件人：${addresses(draft['to'])}\n抄送：${addresses(draft['cc'])}\n\n${draft['body'] ?? ''}',
          ),
        ),
        gap,
        if (status == 'draft') ...[
          muted(c, '服务端不提供历史附件清单，以下只显示本次打开后添加的附件。'),
          for (final name in added.values) tile(c, name, glyph: lawIcon),
          if (size != null) muted(c, size!),
          gap,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TonalButton(
                label: '编辑草稿',
                onPressed: busy
                    ? null
                    : () async {
                        await widget.editDraft();
                        if (c.mounted) Navigator.pop(c);
                      },
              ),
              TonalButton(label: '添加附件', onPressed: busy ? null : attach),
            ],
          ),
          gap,
          FilledButton(
            key: ValueKey(busy),
            onPressed: busy ? null : send,
            child: const Text('核对并发送'),
          ),
        ],
        if (status == 'sent_unknown') ...[
          muted(c, '邮件可能已投递，请先在邮箱核实。'),
          gap,
          OutlinedButton(
            onPressed: busy ? null : send,
            child: const Text('已核实，标记为已发送'),
          ),
        ],
        if (status == 'sending') muted(c, '正在发送，稍后请刷新发送记录。'),
        if (busy) const Center(child: ActivityIndicator()),
      ]),
    );
  }
}
