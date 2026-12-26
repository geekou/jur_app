part of '../application.dart';

Widget _aiDisclaimer(BuildContext c) => Text(
  '本回答由AI生成，内容仅供参考，请仔细甄别',
  textAlign: TextAlign.center,
  style: AppTextStyle.caption2
      .of(c)
      .copyWith(color: c.colorScheme.onSurfaceVariant),
);

class AiPage extends StatefulWidget {
  const AiPage(
    this.api, {
    super.key,
    required this.mobileActions,
    this.onMobileSwipe,
  });
  final JurionaApi api;
  final WidgetBuilder mobileActions;
  final ValueChanged<bool>? onMobileSwipe;
  @override
  State<AiPage> createState() => _AiState();
}

class _AiState extends State<AiPage> {
  bool busy = false;
  final conversations = Conversations();
  bool get agent => conversations.agent;
  final caseNames = <String, String>{};
  String? run, error;
  final input = TextEditingController();
  final scroll = ScrollController();
  final mobileScroll = ScrollController();
  final mobileDrafts = <ThreadKey, _MobileAiDraft>{};
  bool followLatest = true;
  double messageDragStart = 0;
  bool preparing = false;
  double? attachmentProgress;
  _MobileAiActivity? activity;
  int? activeTurn;
  bool get mobile => ViewScope.isMobileOf(context);
  _MobileAiDraft get mobileDraft =>
      mobileDrafts.putIfAbsent(conversations.key, _MobileAiDraft.new);
  void updateMobile(VoidCallback change) => setState(change);
  CancelToken? cancel;
  JurionaApi get api => widget.api;
  String get path => agent ? '/ai/sessions' : '/ai/chats';
  List<Turn> get messages => conversations.messages;
  @override
  void initState() {
    super.initState();
    unawaited(recoverCameraFiles());
  }

  @override
  void dispose() {
    cancel?.cancel();
    input.dispose();
    scroll.dispose();
    mobileScroll.dispose();
    super.dispose();
  }

  void bottom({bool force = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final controller = mobile ? mobileScroll : scroll;
        if (controller.hasClients && (!mobile || followLatest || force)) {
          controller.jumpTo(controller.position.maxScrollExtent);
        }
      });
  void restoreDraft() {
    final text = conversations.draft;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    error = null;
    followLatest = true;
    bottom(force: true);
  }

  Future<void> refresh() async {
    if (busy || preparing || conversations.id == null) return;
    final id = conversations.id!;
    final key = conversations.key;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final (history, details) = await loadTurns(key, id);
      if (mounted && conversations.key == key) {
        setState(() {
          conversations.thread
            ..clear()
            ..addAll(history);
          if (mobile) mobileDraft.details.addAll(details);
        });
        bottom();
      }
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<(List<Turn>, Map<int, _MobileAiActivity>)> loadTurns(
    ThreadKey key,
    String id,
  ) async {
    final details = <int, _MobileAiActivity>{};
    final history = await readChat(
      api,
      id,
      () => mounted,
      agent: key.agent,
      onTurn: (index, row) {
        final info = _MobileAiActivity()..loadHistory(row);
        if (info.sources != null || info.attachments.isNotEmpty) {
          details[index] = info;
        }
      },
    );
    return (history, details);
  }

  void newConversation() {
    if (busy || preparing) return;
    setState(() {
      conversations.select(input.text, null);
      restoreDraft();
    });
    FocusScope.of(context).unfocus();
  }

  ConversationHistory historyList(bool mode) =>
      ConversationHistory(api, mode, conversations.id, (id) {
        if (!mounted) return;
        final current = conversations.id == id && mode == agent;
        setState(() {
          conversations.forget(mode, id);
          mobileDrafts.remove((agent: mode, id: id));
          if (current) restoreDraft();
        });
      }, compact: mobile);

  void history() {
    if (busy) return;
    FocusScope.of(context).unfocus();
    guard(context, () async {
      final mode = agent;
      final row = await drawer<Json>(context, historyList(mode));
      if (row != null) await selectHistory(mode, row);
    });
  }

  Future<void> selectHistory(bool mode, Json x) async {
    if (!mounted || busy || mode != agent) return;
    final id = x['id'] as String?;
    if (id == null) {
      newConversation();
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final linked = x['caseId'] as String?;
      if (mode && linked != null) {
        caseNames[linked] = (await api.get('/cases/$linked'))['title'];
      }
      final key = (agent: mode, id: id);
      final (turns, details) = await loadTurns(key, id);
      if (mounted) {
        setState(() {
          conversations.select(input.text, id, linked: linked, history: turns);
          if (mobile) mobileDraft.details.addAll(details);
          restoreDraft();
        });
      }
    } on DioException catch (e) {
      if (mounted && [403, 404].contains(e.response?.statusCode)) {
        final selected = conversations.id == id;
        conversations.forget(mode, id);
        mobileDrafts.remove((agent: mode, id: id));
        if (selected) restoreDraft();
      }
      rethrow;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickCase() async {
    if (!agent || busy || conversations.id != null) return;
    final selected = await showPage<Json>(
      context,
      '选择关联案件',
      AgentCasePicker(api, conversations.caseId),
    );
    if (!mounted || selected == null) return;
    final id = selected['id'] as String?;
    if (id == conversations.caseId) return;
    if ((input.text.trim().isNotEmpty ||
            mobile && mobileDraft.caseFiles.isNotEmpty) &&
        !await confirm(context, '更改关联案件？', '文字和本地附件草稿会保留，已选案件材料将移除。')) {
      return;
    }
    if (mounted) {
      setState(() {
        if (mobile) mobileDraft.caseFiles.clear();
        conversations.pendingCase = id;
        if (id != null) caseNames[id] = selected['title'];
      });
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (busy || preparing || text.isEmpty) {
      return;
    }
    final draft = mobile ? mobileDraft : null;
    final webSearch = !agent && draft?.search == true;
    if (draft != null) {
      setState(() => preparing = true);
      try {
        if (draft.files.isNotEmpty || draft.caseFiles.isNotEmpty) {
          final names = [
            ...draft.files.map((file) => file.name),
            ...draft.caseFiles.values.map((file) => file.name),
          ];
          if (!await confirm(
            context,
            draft.files.isEmpty ? '授权使用案件材料？' : '授权外发附件？',
            '${names.join('、')}\n材料将通过后端发送给 DeepSeek。临时附件不会归档到案件。',
            action: '授权并发送',
          )) {
            return;
          }
        }
      } finally {
        if (mounted) setState(() => preparing = false);
      }
      if (!mounted) return;
    }
    final token = CancelToken();
    cancel = token;
    setState(() {
      busy = true;
      error = null;
      followLatest = true;
      activity = mobile ? _MobileAiActivity() : null;
    });
    List<(String, String)>? turns;
    bool added = false;
    try {
      var attachmentIds = const <String>[];
      if (draft != null && draft.files.isNotEmpty) {
        setState(() => attachmentProgress = 0);
        try {
          attachmentIds = await uploadTemporaryFiles(draft, token);
        } on DioException catch (e) {
          throw Failure(explain(e));
        }
        if (!mounted) return;
      }
      if (draft != null && draft.caseFiles.isNotEmpty) {
        setState(() => attachmentProgress = 0);
        try {
          await prepareCaseFiles(draft, token);
        } on DioException catch (e) {
          // A missing material does not invalidate the Agent session.
          throw Failure(explain(e));
        }
        if (!mounted) return;
      }
      if (conversations.id == null) {
        final previous = conversations.key;
        final created = await api.post(
          path,
          agent
              ? {
                  'title': String.fromCharCodes(text.runes.take(36)),
                  'caseId': ?conversations.caseId,
                }
              : <String, dynamic>{},
          cancel: token,
        );
        if (!mounted) return;
        conversations.created(created['id'] as String);
        if (draft != null) {
          mobileDrafts.remove(previous);
          mobileDrafts[conversations.key] = draft;
        }
      }
      final id = conversations.id!;
      setState(() => attachmentProgress = null);
      turns = conversations.thread;
      final thread = turns;
      setState(() {
        thread.add((text, ''));
        activeTurn = thread.length - 1;
        if (draft != null) {
          activity?.attachments = [
            ...draft.files.map((file) => file.name),
            ...draft.caseFiles.values.map((file) => file.name),
          ];
        }
        added = true;
        input.clear();
      });
      bottom();
      if (!agent) {
        final answer = StringBuffer();
        try {
          await for (final delta in api.chat(
            id,
            text,
            token,
            thinking: draft == null ? null : draft.thinking ?? 'none',
            webSearch: webSearch,
            attachmentIds: attachmentIds,
            onEvent: mobile ? mobileEvent : null,
          )) {
            if (!mounted) return;
            answer.write(delta);
            setState(() => thread.last = (text, answer.toString()));
            bottom();
          }
          if (answer.isEmpty) throw const Failure('服务未返回正文');
          if (activity?.citedAnswer case final cited?) {
            final limit = answer.toString().endsWith('（已达到回复长度上限）');
            setState(
              () => thread.last = (
                text,
                '$cited${limit ? '\n\n（已达到回复长度上限）' : ''}',
              ),
            );
          }
        } catch (e) {
          if (!mounted ||
              token.isCancelled ||
              e is DioException && e.response != null) {
            rethrow;
          }
          final (history, details) = await loadTurns(conversations.key, id);
          if (!mounted) return;
          final saved =
              history.length >= thread.length &&
              history[thread.length - 1].$1 == text;
          thread
            ..clear()
            ..addAll(history);
          added = false;
          if (!saved) rethrow;
          draft?.details.addAll(details);
        }
      } else {
        final job = await api.post('$path/$id/runs', {
          'message': text,
          'thinking': ?draft?.thinking,
          'model': ?draft?.model,
          if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
          'externalScope': draft?.caseFiles.isNotEmpty == true
              ? 'approved_documents'
              : 'none',
          if (draft != null && draft.caseFiles.isNotEmpty) ...{
            'documentsConfirmed': true,
            'documentIds': draft.caseFiles.keys.toList(),
          },
        }, cancel: token);
        run = job['runId'];
        if (!mounted) {
          return;
        }
        setState(() {});
        var last = '', answer = '';
        bool done = false;
        for (var attempt = 0; attempt < 3; attempt++) {
          try {
            await for (final (name, data, eventId) in api.events(
              run!,
              last,
              token,
            )) {
              if (!mounted) {
                return;
              }
              last = eventId;
              if (mobile) mobileEvent(name, data);
              if (name == 'run.failed') {
                if (data['code'] == 'AI_ATTACHMENT_UNAVAILABLE') {
                  draft?.uploaded.clear();
                  throw const Failure('临时附件不可用或已过期，请重新发送以重新上传');
                }
                throw const Failure('Agent 任务失败');
              }
              if (name == 'run.completed') {
                answer = data['content'] ?? answer;
                done = true;
                break;
              }
              if (name == 'message.delta') {
                final choices = data['choices'] ?? data['response']?['choices'];
                final first = choices is List ? choices.firstOrNull : null;
                final delta = first is Map ? first['delta'] : null;
                if (delta is Map && delta['role'] == 'tool') continue;
                final chunk =
                    data['text'] ??
                    data['content'] ??
                    (delta is Map ? delta['content'] : null);
                if (chunk is! String || chunk.isEmpty) continue;
                answer += chunk;
                setState(() => thread.last = (text, answer));
                bottom();
              }
            }
          } on DioException catch (e) {
            if (token.isCancelled || e.response != null) {
              rethrow;
            }
          }
          if (done) break;
          final state = await api.get('/ai/runs/$run');
          if (state['status'] == 'failed') {
            if (state['errorCode'] == 'AI_ATTACHMENT_UNAVAILABLE') {
              draft?.uploaded.clear();
              throw const Failure('临时附件不可用或已过期，请重新发送以重新上传');
            }
            throw Failure('任务结束：${state['errorCode'] ?? '执行失败'}');
          }
        }
        if (!done || answer.isEmpty) {
          throw const Failure('未收到完整回复，请核实任务状态后再试');
        }
        thread.last = (text, answer);
      }
      if (draft != null && activity != null) {
        if (activity!.hasDetails ||
            activity!.attachments.isNotEmpty ||
            activity!.sources != null) {
          final index = activeTurn!;
          activity!.sources ??= draft.details[index]?.sources;
          draft.details[index] = activity!;
        }
        draft.caseFiles.clear();
        draft.files.clear();
        draft.uploaded.clear();
      }
      bottom();
    } catch (e) {
      final body = e is DioException ? e.response?.data : null;
      if (body is Map && body['code'] == 'AI_ATTACHMENT_UNAVAILABLE') {
        draft?.uploaded.clear();
      }
      if (added) {
        turns!.removeLast();
      }
      if (e is DioException && [403, 404].contains(e.response?.statusCode)) {
        final target = conversations.id;
        if (target != null) {
          mobileDrafts.remove(conversations.key);
          conversations.forget(agent, target);
        } else if (agent) {
          conversations.pendingCase = null;
        }
      }
      if (mounted) {
        input.text =
            e is DioException && [403, 404].contains(e.response?.statusCode)
            ? conversations.draft
            : text;
        error = explain(e);
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          run = null;
          cancel = null;
          activity = null;
          activeTurn = null;
          attachmentProgress = null;
        });
      }
    }
  }

  Future<void> stop() async {
    final token = cancel;
    final id = run;
    if (id != null) await api.post('/ai/runs/$id/cancel', {});
    token?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    if (mobile) return buildMobile();
    final c = context;
    final keyboardOpen = MediaQuery.viewInsetsOf(c).bottom > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        children: [
          if (!keyboardOpen)
            Row(
              children: [
                TonalButton(
                  label: agent ? 'AI Agent' : 'AI 对话',
                  glyph: aiIcon,
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          conversations.toggle(input.text);
                          restoreDraft();
                        }),
                ),
                const SizedBox(width: 8),
                const Spacer(),
                icon(
                  Glyphs.check,
                  '写入提案',
                  () => showPage(c, '写入提案', Proposals(api)),
                ),
                icon(plusIcon, '新建会话', busy ? null : newConversation),
              ],
            ),
          if (agent && !keyboardOpen)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: tile(
                c,
                conversations.caseId == null
                    ? (conversations.id == null ? '关联案件' : '未关联案件')
                    : caseNames[conversations.caseId] ?? '已关联案件',
                glyph: caseIcon,
                sub: conversations.id == null
                    ? '可选，仅当前 Agent 会话使用'
                    : '更换案件请新建会话',
                tap: busy || conversations.id != null ? null : pickCase,
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          GlyphIcon(
                            aiIcon,
                            size: 48,
                            color: c.colorScheme.primary,
                          ),
                          gap,
                          Text(
                            agent ? '描述要处理的任务' : '今天想咨询什么？',
                            style: AppTextStyle.title3.of(c),
                          ),
                          gap,
                          muted(
                            c,
                            agent
                                ? '默认关闭文档外发与公开搜索。可以从历史会话继续已完成的问答。'
                                : '普通对话只使用聊天文本。服务端明文保存问答，请勿输入未经授权的材料。',
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    controller: scroll,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    children: [
                      for (final (q, a) in messages) ...[
                        Align(
                          alignment: Alignment.centerRight,
                          child: panel(c, SelectableText(q), active: true),
                        ),
                        gap,
                        SelectableText(a.isEmpty ? '正在处理…' : a),
                        if (!busy && a.isNotEmpty)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () =>
                                  propose(c, api, a, conversations.caseId),
                              child: const Text('拟为写入提案'),
                            ),
                          ),
                        const SizedBox(height: 20),
                      ],
                    ],
                  ),
          ),
          if (error != null)
            Text(
              error!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.colorScheme.error),
            ),
          if (!keyboardOpen) ...[_aiDisclaimer(c), const SizedBox(height: 5)],
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: input,
                  enabled: !busy,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: agent ? '输入 Agent 任务' : '输入问题',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (busy && cancel == null)
                const ActivityIndicator()
              else if (busy)
                TextButton(
                  onPressed: cancel == null ? null : () => guard(c, stop),
                  child: const Text('停止'),
                )
              else
                FilledButton(onPressed: send, child: const Text('发送')),
            ],
          ),
        ],
      ),
    );
  }
}
