part of '../application.dart';

class AiPage extends StatefulWidget {
  const AiPage(this.api, {super.key});
  final JurionaApi api;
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
  CancelToken? cancel;
  JurionaApi get api => widget.api;
  String get path => agent ? '/ai/sessions' : '/ai/chats';
  List<Turn> get messages => conversations.messages;
  @override
  void dispose() {
    cancel?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
    }
  });
  void restoreDraft() {
    final text = conversations.draft;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    error = null;
    bottom();
  }

  Future<void> refresh() async {
    if (busy || agent || conversations.id == null) return;
    final id = conversations.id!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final history = await readChat(api, id, () => mounted);
      if (mounted && conversations.id == id && !agent) {
        setState(() {
          conversations.thread
            ..clear()
            ..addAll(history);
        });
        bottom();
      }
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void newConversation() {
    if (busy) return;
    setState(() {
      conversations.select(input.text, null);
      restoreDraft();
    });
    FocusScope.of(context).unfocus();
  }

  ConversationHistory historyList(
    bool mode, {
    ValueChanged<Json>? onSelected,
  }) => ConversationHistory(api, mode, conversations.id, (id) {
    if (!mounted) return;
    final current = conversations.id == id && mode == agent;
    setState(() {
      conversations.forget(mode, id);
      if (current) restoreDraft();
    });
  }, onSelected: onSelected);

  Widget historyPopup() {
    if (busy) {
      return const PopupMenu(items: [PopupMenuItem(label: '请等待当前操作完成')]);
    }
    final mode = agent;
    return historyList(
      mode,
      onSelected: (row) {
        if (mounted) guard(context, () => selectHistory(mode, row));
      },
    );
  }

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
      final turns = mode ? null : await readChat(api, id, () => mounted);
      if (mounted) {
        setState(() {
          conversations.select(input.text, id, linked: linked, history: turns);
          restoreDraft();
        });
      }
    } on DioException catch (e) {
      if (mounted && [403, 404].contains(e.response?.statusCode)) {
        final selected = conversations.id == id;
        conversations.forget(mode, id);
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
    if (input.text.trim().isNotEmpty &&
        !await confirm(context, '更改关联案件？', '当前草稿会保留，请核对内容后再发送。')) {
      return;
    }
    if (mounted) {
      setState(() {
        conversations.pendingCase = id;
        if (id != null) caseNames[id] = selected['title'];
      });
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (busy || text.isEmpty) {
      return;
    }
    final token = CancelToken();
    cancel = token;
    setState(() {
      busy = true;
      error = null;
    });
    List<(String, String)>? turns;
    bool added = false;
    try {
      if (conversations.id == null) {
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
      }
      final id = conversations.id!;
      turns = conversations.thread;
      final thread = turns;
      setState(() {
        thread.add((text, ''));
        added = true;
        input.clear();
      });
      bottom();
      if (!agent) {
        final answer = StringBuffer();
        try {
          await for (final delta in api.chat(id, text, token)) {
            if (!mounted) return;
            answer.write(delta);
            setState(() => thread.last = (text, answer.toString()));
            bottom();
          }
          if (answer.isEmpty) throw const Failure('服务未返回正文');
        } catch (e) {
          if (!mounted ||
              token.isCancelled ||
              e is DioException && e.response != null) {
            rethrow;
          }
          final history = await readChat(api, id, () => mounted);
          if (!mounted) return;
          final saved =
              history.length >= thread.length &&
              history[thread.length - 1].$1 == text;
          thread
            ..clear()
            ..addAll(history);
          added = false;
          if (!saved) rethrow;
        }
      } else {
        final job = await api.post('$path/$id/runs', {
          'message': text,
          'externalScope': 'none',
        }, cancel: token);
        run = job['runId'];
        if (!mounted) {
          return;
        }
        setState(() {});
        var last = '', answer = '';
        bool done = false;
        for (var attempt = 0; attempt < 3 && !done; attempt++) {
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
              if (name == 'run.failed') {
                throw const Failure('Agent 任务失败');
              }
              if (name == 'run.completed') {
                answer = data['content'] ?? answer;
                done = true;
                break;
              }
              if (name == 'message.delta') {
                final choices = data['choices'] ?? data['response']?['choices'];
                final chunk =
                    data['text'] ??
                    data['content'] ??
                    (choices is List && choices.isNotEmpty
                        ? (choices.first['delta']?['content'])
                        : null);
                if (chunk is String) answer += chunk;
                setState(() => thread.last = (text, answer));
                bottom();
              }
            }
          } on DioException catch (e) {
            if (token.isCancelled || e.response != null) {
              rethrow;
            }
          }
          final state = await api.get('/ai/runs/$run');
          if (state['status'] == 'failed') {
            throw Failure('任务结束：${state['errorCode'] ?? '执行失败'}');
          }
        }
        if (!done || answer.isEmpty) {
          throw const Failure('未收到完整回复，请核实任务状态后再试');
        }
        thread.last = (text, answer);
      }
      bottom();
    } catch (e) {
      if (added) {
        turns!.removeLast();
      }
      if (e is DioException && [403, 404].contains(e.response?.statusCode)) {
        final target = conversations.id;
        if (target != null) {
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
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                                ? '默认关闭文档外发与公开搜索。历史会话仅显示本次打开后的内容。'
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
          if (!keyboardOpen) ...[
            muted(c, 'AI 生成，待律师复核'),
            const SizedBox(height: 5),
          ],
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
                  onPressed: cancel == null
                      ? null
                      : () => guard(c, () async {
                          final token = cancel;
                          if (run != null) {
                            await api.post('/ai/runs/$run/cancel', {});
                          }
                          token?.cancel();
                        }),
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
