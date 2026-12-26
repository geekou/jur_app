part of '../application.dart';

const _sendGlyph = Glyph([
  GlyphPath('M12 20V4M5 11L12 4L19 11', role: GlyphRole.line),
]);
const _stopGlyph = Glyph([GlyphBox(6, 6, 18, 18, 2)]);
const _writeGlyph = Glyph([
  GlyphPath('M4 20L5 15L16 4L20 8L9 19Z', role: GlyphRole.line),
]);
const _expandGlyph = Glyph([
  GlyphPath('M9 4H4V9M15 4H20V9M9 20H4V15M15 20H20V15', role: GlyphRole.line),
]);
const _chatGlyph = Glyph([
  GlyphPath(
    'M5 4H19Q22 4 22 7V14Q22 17 19 17H11L6 21V17H5Q2 17 2 14V7Q2 4 5 4Z',
    role: GlyphRole.line,
  ),
  GlyphPath('M7 9H17M7 12H14', role: GlyphRole.line),
]);
const _thinkingGlyph = Glyph([
  GlyphPath(
    'M9 18V16Q9 15 7.5 13.5Q6 12 6 9A6 6 0 0 1 18 9Q18 12 16.5 13.5Q15 15 15 16V18ZM10 21H14',
    role: GlyphRole.line,
  ),
]);
const _webGlyph = Glyph([
  GlyphCircle(12, 12, 9, role: GlyphRole.line),
  GlyphPath(
    'M3 12H21M12 3C7 7 7 17 12 21C17 17 17 7 12 3Z',
    role: GlyphRole.line,
  ),
]);
const _trashGlyph = Glyph([
  GlyphPath(
    'M4 7H20M9 7V4H15V7M6 7L7 20H17L18 7M10 10V17M14 10V17',
    role: GlyphRole.line,
  ),
]);

const _efforts = {'none': '关闭', 'low': '低', 'high': '高', 'max': '最高'};

class _MobileAiDraft {
  String? thinking, model;
  bool search = false;
  final files = <XFile>[];
  final uploaded = <XFile, _TemporaryAiFile>{};
  final caseFiles = <String, _CaseAiFile>{};
  final details = <int, _MobileAiActivity>{};
}

class _MobileAiActivity {
  final started = Stopwatch()..start();
  int? thinkingStart, thinkingEnd;
  final tools = <String, String>{};
  final returnedTools = <String>{};
  List<String> attachments = [];
  List<_AiSource>? sources;
  String? citedAnswer;
  bool searching = false;

  void loadHistory(Json row) {
    if (row['attachments'] case final List values) {
      attachments = values
          .whereType<Map>()
          .map((item) => item['filename'])
          .whereType<String>()
          .toList();
    }
    if (row['sources'] case final List values) {
      final parsed = _AiSource.parse(values);
      if (parsed.isNotEmpty) sources = parsed;
    }
  }

  bool get hasDetails => thinkingStart != null || tools.isNotEmpty;
  int get thinkingSeconds =>
      ((thinkingEnd ?? started.elapsedMilliseconds) - thinkingStart!) ~/ 1000;

  void record(String event, Json data) {
    if (event == 'search.completed' && data['sources'] is List) {
      sources = _AiSource.parse(data['sources']);
      citedAnswer = data['answer'] as String?;
      searching = false;
    }
    if (event == 'search.started') searching = true;
    if (event == 'reasoning.delta' || event == 'thinking.started') {
      thinkingStart ??= started.elapsedMilliseconds;
    } else if (event == 'message.delta' ||
        event == 'thinking.completed' ||
        event == 'run.completed' ||
        event == 'chat.completed') {
      if (thinkingStart != null) thinkingEnd ??= started.elapsedMilliseconds;
    }
    if (event != 'agent.event' && event != 'message.delta') return;
    final response = data['response'];
    final choices = response is Map ? response['choices'] : data['choices'];
    if (choices is! List) return;
    for (final choice in choices.whereType<Map>()) {
      for (final key in ['message', 'delta']) {
        final message = choice[key];
        if (message is! Map) continue;
        final toolId = message['tool_id'];
        if (message['role'] == 'tool' && toolId is String) {
          returnedTools.add(toolId);
        }
        final calls = message['tool_calls'];
        if (calls is List) {
          for (final call in calls.whereType<Map>()) {
            final id = call['id'];
            final function = call['function'];
            if (id is! String || id.isEmpty || function is! Map) continue;
            tools.putIfAbsent(
              id,
              () =>
                  const {
                    'search_laws': '检索法规',
                    'deepseek_web_search': '公开网络搜索',
                    'deepseek_read_url': '读取公开网页',
                    'get_case': '查询案件信息',
                  }[function['name']] ??
                  '调用工具',
            );
          }
        }
      }
    }
  }
}

class _AiSource {
  const _AiSource(this.number, this.title, this.url, this.snippet);
  final int number;
  final String title, url, snippet;

  static List<_AiSource> parse(List items) => [
    for (final item in items.whereType<Map>())
      if (item['number'] is int &&
          item['title'] is String &&
          item['url'] is String)
        _AiSource(
          item['number'],
          item['title'],
          item['url'],
          (item['snippet'] ?? '').toString(),
        ),
  ];
}

void _openAiSource(BuildContext c, _AiSource entry) {
  showPage(
    c,
    '公开搜索来源',
    page([
      heading(c, '[${entry.number}] ${entry.title}'),
      SelectableText(entry.snippet),
      gap,
      SelectableText(entry.url),
      source(c, entry.url),
    ]),
  );
}

extension _MobileAi on _AiState {
  void mobileEvent(String name, Json data) {
    if (!mounted || activity == null) return;
    activity!.record(name, data);
    if (name != 'message.delta') {
      updateMobile(() {});
      bottom();
    }
  }

  void changeMode(bool next) {
    if (busy || preparing || agent == next) return;
    updateMobile(() {
      conversations.toggle(this.input.text);
      restoreDraft();
    });
  }

  Widget buildMobile() {
    final c = context;
    final keyboard = MediaQuery.viewInsetsOf(c).bottom > 0;
    final usableHeight =
        MediaQuery.sizeOf(c).height - MediaQuery.viewInsetsOf(c).bottom;
    final compact = usableHeight < 340;
    final locked = busy || preparing;
    return Column(
      children: [
        if (!compact)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Row(
              children: [
                icon(menuIcon, '历史会话', locked ? null : history),
                Flexible(
                  flex: 12,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _AiModeSwitch(
                      agent: agent,
                      onChanged: locked ? null : changeMode,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '新建会话',
                  icon: const GlyphIcon(_writeGlyph),
                  iconSize: 19,
                  onPressed: locked ? null : newConversation,
                ),
                const Spacer(),
                widget.mobileActions(c),
              ],
            ),
          ),
        if (agent && !keyboard)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TonalButton(
                glyph: caseIcon,
                label: conversations.caseId == null
                    ? (conversations.id == null ? '关联案件' : '未关联案件')
                    : caseNames[conversations.caseId] ?? '已关联案件',
                onPressed: locked || conversations.id != null ? null : pickCase,
              ),
            ),
          ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragDown: (details) {
              messageDragStart = details.globalPosition.dx;
            },
            onHorizontalDragEnd: (details) {
              final dx = details.globalPosition.dx - messageDragStart;
              if (dx.abs() < 56 || widget.onMobileSwipe == null) return;
              FocusScope.of(c).unfocus();
              widget.onMobileSwipe!(dx < 0);
            },
            child: messages.isEmpty ? mobileWelcome() : mobileMessages(),
          ),
        ),
        if (error != null && !compact)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote
                    .of(c)
                    .copyWith(color: c.colorScheme.error),
              ),
            ),
          ),
        Padding(
          // Keep the editor mounted when the keyboard hides adjacent rows.
          key: const ValueKey('ai-composer'),
          padding: EdgeInsets.fromLTRB(12, 4, 12, compact ? 4 : 8),
          child: mobileComposer(compact: compact),
        ),
        if (!keyboard)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: _aiDisclaimer(c),
          ),
      ],
    );
  }

  Widget mobileWelcome() {
    final c = context;
    final name = (apiUser(c)['displayName'] as String? ?? '').trim();
    final suggestions = agent
        ? const {
            '整理案件时间线': '请按日期整理案件时间线，并指出需要补充核实的事实。',
            '分析案件证据': '请梳理案件证据、证明目的及有待补强的环节。',
            '制定办案计划': '请根据目前的案件阶段拟定办案计划和优先事项。',
            '梳理争议焦点': '请梳理本案争议焦点，并列出每一项需要核实的事实。',
          }
        : const {
            '合同审查': '请帮我审查下面的合同，按风险、原因和修改建议分项说明：\n',
            '法律咨询': '我想咨询以下法律问题，请先指出还需要补充哪些事实：\n',
            '文书起草': '请根据以下事实起草一份文书，并标出需要人工填写的内容：\n',
            '法规检索': '请列出与下列问题相关的中国现行法律法规及待核对的条文：\n',
          };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: FadeThroughBox(
          alignment: Alignment.center,
          child: Column(
            key: ValueKey(agent),
            children: [
              if (agent) ...[
                GlyphIcon(aiIcon, size: 40, color: c.colorScheme.primary),
                gap,
              ],
              Text(
                agent
                    ? '需要我协助处理什么？'
                    : name.isEmpty
                    ? '你好'
                    : '你好，$name',
                style: AppTextStyle.title2.of(c, emphasized: true),
                textAlign: TextAlign.center,
              ),
              if (!agent) ...[const SizedBox(height: 4), muted(c, '今天想咨询什么？')],
              gap,
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in suggestions.entries)
                    TonalButton(
                      label: entry.key,
                      onPressed: busy || preparing
                          ? null
                          : () => fillComposer(entry.value),
                    ),
                ],
              ),
              gap,
              Text(
                agent ? '可先关联案件，或从历史会话继续已完成的问答。' : '聊天记录由服务端保存，请勿输入未经授权的材料。',
                style: AppTextStyle.footnote
                    .of(c)
                    .copyWith(color: c.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void fillComposer(String text) {
    this.input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Widget mobileMessages() => Stack(
    children: [
      NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // Only user-driven scrolling changes whether new tokens follow the viewport.
          if (notification.depth == 0 &&
              (notification is UserScrollNotification ||
                  notification is ScrollUpdateNotification &&
                      notification.dragDetails != null)) {
            final next = notification.metrics.extentAfter < 48;
            if (next != followLatest) updateMobile(() => followLatest = next);
          }
          return false;
        },
        child: ListView.builder(
          controller: mobileScroll,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          itemCount: messages.length,
          itemBuilder: (_, index) {
            final (question, answer) = messages[index];
            final live = activity != null && index == activeTurn;
            final details = live ? activity : mobileDraft.details[index];
            return mobileTurn(question, answer, details, live);
          },
        ),
      ),
      if (!followLatest)
        Positioned(
          right: 16,
          bottom: 8,
          child: IconButton.filled(
            tooltip: '回到最新',
            icon: const GlyphIcon(Glyphs.chevronDown),
            onPressed: () {
              updateMobile(() => followLatest = true);
              if (mobileScroll.hasClients) {
                final end = mobileScroll.position.maxScrollExtent;
                final duration = context.motionDuration(commonDuration);
                if (duration == Duration.zero) {
                  mobileScroll.jumpTo(end);
                } else {
                  unawaited(
                    mobileScroll.animateTo(
                      end,
                      duration: duration,
                      curve: Easing.standardDecelerate,
                    ),
                  );
                }
              }
            },
          ),
        ),
    ],
  );

  Widget mobileTurn(
    String question,
    String answer,
    _MobileAiActivity? details,
    bool live,
  ) {
    final c = context;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (c, box) => Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .78),
                child: ContextMenuRegion(
                  menuItems: [
                    PopupMenuItem(
                      label: '复制',
                      glyph: Glyphs.copy,
                      onPressed: () => copyMessage(question),
                    ),
                    PopupMenuItem(
                      label: '编辑后发送',
                      glyph: _writeGlyph,
                      onPressed: busy || preparing
                          ? null
                          : () => editFromMessage(question),
                    ),
                  ],
                  child: panel(
                    c,
                    Text(question, style: AppTextStyle.body.of(c)),
                    active: true,
                    inset: 12,
                  ),
                ),
              ),
            ),
          ),
          if (details != null && details.attachments.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: muted(c, details.attachments.join(' · ')),
            ),
          gap,
          if (details?.searching == true) muted(c, 'DeepSeek 正在联网搜索…'),
          if (details?.hasDetails == true) _AiActivityView(details!),
          if (answer.isEmpty)
            Row(
              spacing: 8,
              children: [
                const SizedBox.square(
                  dimension: 16,
                  child: ActivityIndicator(),
                ),
                muted(c, '正在生成回答…'),
              ],
            )
          else
            _ChatMarkdown(answer, sources: details?.sources ?? const []),
          if (details?.sources case final sources?) ...[
            const SizedBox(height: 8),
            if (sources.isEmpty)
              muted(c, '本次回答没有返回网页引用')
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final result in sources)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: Chip(
                        label: '[${result.number}] ${result.title}',
                        onPressed: () => _openAiSource(c, result),
                      ),
                    ),
                ],
              ),
          ],
          if (!live && answer.isNotEmpty)
            Row(
              children: [
                icon(Glyphs.copy, '复制回答', () => copyMessage(answer)),
                icon(
                  Glyphs.check,
                  '拟为写入提案',
                  () => propose(c, api, answer, conversations.caseId),
                ),
                PopupAnchor(
                  targetBuilder: (open) => icon(Glyphs.more, '消息操作', open),
                  popupBuilder: (_) => PopupMenu(
                    items: [
                      PopupMenuItem(
                        label: '重新生成',
                        glyph: refreshIcon,
                        onPressed: busy || preparing
                            ? null
                            : () => regenerate(question),
                      ),
                      PopupMenuItem(
                        label: '编辑原问题',
                        glyph: _writeGlyph,
                        onPressed: busy || preparing
                            ? null
                            : () => editFromMessage(question),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  void copyMessage(String text) =>
      guard(context, () => Clipboard.setData(ClipboardData(text: text)));

  void editFromMessage(String text) => guard(context, () async {
    if (this.input.text.trim().isNotEmpty &&
        this.input.text != text &&
        !await confirm(context, '替换输入草稿？', '会用这条历史消息替换当前输入框的文字。')) {
      return;
    }
    if (mounted) fillComposer(text);
  });

  void regenerate(String question) => guard(context, () async {
    if (this.input.text.trim().isNotEmpty ||
        mobileDraft.files.isNotEmpty ||
        mobileDraft.caseFiles.isNotEmpty) {
      await notify(context, '请先处理输入框中的草稿和附件。');
      return;
    }
    if (!await confirm(
          context,
          '重新生成回答？',
          '将以新消息再次发送原问题，不重新附加文件，也不会替换旧回答。',
          action: '重新生成',
        ) ||
        !mounted) {
      return;
    }
    fillComposer(question);
    await send();
  });

  Widget mobileComposer({required bool compact}) {
    final c = context;
    final colors = c.colorScheme;
    final draft = mobileDraft;
    final locked = busy || preparing;
    return Surface(
      shape: AppShape.xxl.copyWith(
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55)),
      ),
      color: SurfaceLevel.card.colorOf(colors),
      elevation: 8,
      shadowColor: colors.shadow.withValues(alpha: .42),
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, compact ? 5 : 10, 10, compact ? 4 : 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact &&
                (draft.files.isNotEmpty || draft.caseFiles.isNotEmpty))
              attachmentStrip(draft, locked),
            if (!compact && attachmentProgress != null)
              LinearProgressIndicator(value: attachmentProgress),
            Padding(
              padding: EdgeInsets.fromLTRB(
                6,
                compact ? 2 : 6,
                2,
                compact ? 2 : 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: this.input,
                      enabled: !locked,
                      minLines: 1,
                      maxLines: compact ? 1 : 6,
                      style: AppTextStyle.body.of(c),
                      enableIMEPersonalizedLearning: false,
                      decoration: InputDecoration.collapsed(
                        hintText: agent ? '描述 Agent 要处理的任务' : '发消息…',
                      ),
                    ),
                  ),
                  if (!compact)
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: this.input,
                      builder: (_, value, _) => value.text.isEmpty
                          ? const SizedBox.shrink()
                          : icon(
                              _expandGlyph,
                              '全屏编辑',
                              locked ? null : expandComposer,
                            ),
                    ),
                ],
              ),
            ),
            Row(
              spacing: 4,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 6,
                      children: agent
                          ? [
                              PopupAnchor(
                                targetBuilder: (open) => Chip(
                                  label: switch (draft.model) {
                                    'deepseek-flash' => '模型：Flash',
                                    'deepseek-v4-pro' => '模型：Pro',
                                    final model? =>
                                      '模型：${String.fromCharCodes(model.runes.take(10))}',
                                    null => '模型',
                                  },
                                  onPressed: locked ? null : open,
                                ),
                                popupBuilder: (_) => _AiModelMenu(
                                  api: api,
                                  selected: draft.model,
                                  onSelected: (model) {
                                    if (mounted) {
                                      updateMobile(() => draft.model = model);
                                    }
                                  },
                                ),
                              ),
                              PopupAnchor(
                                targetBuilder: (open) => Chip(
                                  label:
                                      '强度：${_efforts[draft.thinking] ?? '默认'}',
                                  onPressed: locked ? null : open,
                                ),
                                popupBuilder: (_) => PopupMenu(
                                  items: [
                                    PopupMenuItem(
                                      label: '账号默认',
                                      checked: draft.thinking == null,
                                      onPressed: () => updateMobile(
                                        () => draft.thinking = null,
                                      ),
                                    ),
                                    for (final option in _efforts.entries)
                                      PopupMenuItem(
                                        label: option.value,
                                        checked: draft.thinking == option.key,
                                        onPressed: () => updateMobile(
                                          () => draft.thinking = option.key,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ]
                          : [
                              _AiComposerOption(
                                label: '深度思考',
                                glyph: _thinkingGlyph,
                                selected: draft.thinking == 'high',
                                onPressed: locked
                                    ? null
                                    : () {
                                        updateMobile(
                                          () => draft.thinking =
                                              draft.thinking == 'high'
                                              ? 'none'
                                              : 'high',
                                        );
                                      },
                              ),
                              _AiComposerOption(
                                label: '智能搜索',
                                glyph: _webGlyph,
                                selected: draft.search,
                                hint: '启用后，DeepSeek 可根据对话内容联网搜索',
                                onPressed: locked
                                    ? null
                                    : () => updateMobile(
                                        () => draft.search = !draft.search,
                                      ),
                              ),
                            ],
                    ),
                  ),
                ),
                attachmentMenu(locked: locked),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: this.input,
                  builder: (_, value, _) {
                    final sending = cancel != null;
                    final enabled =
                        sending || !locked && value.text.trim().isNotEmpty;
                    return IconButton.filled(
                      key: ValueKey((sending, enabled)),
                      tooltip: sending ? '停止生成' : '发送',
                      icon: GlyphIcon(sending ? _stopGlyph : _sendGlyph),
                      onPressed: !enabled
                          ? null
                          : sending
                          ? () => guard(c, stop)
                          : send,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void expandComposer() async {
    final result = await showPage<String>(
      context,
      '编辑消息',
      _AiTextEditor(this.input.text),
    );
    if (mounted && result != null) fillComposer(result);
  }
}

class _AiModelMenu extends StatefulWidget {
  const _AiModelMenu({
    required this.api,
    required this.selected,
    required this.onSelected,
  });
  final JurionaApi api;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  State<_AiModelMenu> createState() => _AiModelMenuState();
}

class _AiModelMenuState extends State<_AiModelMenu> {
  late Future<Json> models = widget.api.get('/ai/models');

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: models,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const PopupMenu(items: [PopupMenuItem(label: '正在加载模型…')]);
      }
      if (snapshot.hasError) {
        final error = snapshot.error!;
        return PopupMenu(
          items: [
            PopupMenuItem(
              label: '无法加载模型',
              subtitle:
                  error is DioException && error.response?.statusCode == 404
                  ? '当前后端未提供模型列表接口'
                  : explain(error),
            ),
            PopupMenuItem(
              label: '重试',
              glyph: refreshIcon,
              keepsOpen: true,
              onPressed: () {
                setState(() {
                  models = widget.api.get('/ai/models');
                });
              },
            ),
          ],
        );
      }
      final profile = snapshot.requireData;
      return PopupMenu(
        items: [
          PopupMenuItem(
            label: '账号默认',
            subtitle: profile['defaultModel']?.toString(),
            checked: widget.selected == null,
            onPressed: () => widget.onSelected(null),
          ),
          for (final option
              in (profile['items'] as List? ?? const []).whereType<Map>())
            if (option['id'] case final String id)
              PopupMenuItem(
                label: id,
                subtitle: option['attachments'] == true ? '支持临时附件' : null,
                checked: widget.selected == id,
                onPressed: () => widget.onSelected(id),
              ),
        ],
      );
    },
  );
}

class _AiModeSwitch extends StatelessWidget {
  const _AiModeSwitch({required this.agent, required this.onChanged});
  final bool agent;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext c) {
    final colors = c.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 126),
      child: Surface(
        shape: AppShape.full,
        color: SurfaceLevel.block.colorOf(colors),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Row(
            children: [
              for (final (mode, name, glyph) in const [
                (false, '对话', _chatGlyph),
                (true, '工作', caseIcon),
              ])
                Expanded(
                  flex: mode == agent ? 2 : 1,
                  child: Semantics(
                    label: '切换到$name',
                    selected: mode == agent,
                    child: PressSurface(
                      shape: AppShape.full,
                      fill: mode == agent
                          ? colors.primaryContainer
                          : const Color(0x00000000),
                      foreground: mode == agent
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                      selected: mode == agent,
                      look: PressLook.tint,
                      minimum: const BoxConstraints(minHeight: 34),
                      onPressed: onChanged == null
                          ? null
                          : () => onChanged!(mode),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 4,
                        children: [
                          GlyphIcon(glyph, size: 15),
                          if (mode == agent)
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.footnote
                                    .of(c, emphasized: true)
                                    .copyWith(color: colors.onPrimaryContainer),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AiComposerOption extends StatelessWidget {
  const _AiComposerOption({
    required this.label,
    required this.glyph,
    required this.selected,
    required this.onPressed,
    this.hint,
  });
  final String label;
  final Glyph glyph;
  final bool selected;
  final VoidCallback? onPressed;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final ink = onPressed == null
        ? colors.onSurfaceVariant.withValues(alpha: .55)
        : selected
        ? colors.primary
        : colors.onSurfaceVariant;
    return Semantics(
      hint: hint,
      child: PressSurface(
        selected: selected,
        shape: AppShape.full,
        side: BorderSide(
          color: selected
              ? colors.primary.withValues(alpha: .22)
              : colors.outlineVariant.withValues(alpha: .65),
        ),
        fill: selected
            ? colors.primaryContainer
            : SurfaceLevel.block.colorOf(colors),
        foreground: ink,
        look: PressLook.tint,
        tapTarget: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            GlyphIcon(glyph, size: 16, color: ink),
            Text(
              label,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiTextEditor extends StatefulWidget {
  const _AiTextEditor(this.text);
  final String text;

  @override
  State<_AiTextEditor> createState() => _AiTextEditorState();
}

class _AiTextEditorState extends State<_AiTextEditor> {
  late final controller = TextEditingController(text: widget.text);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            autofocus: true,
            expands: true,
            minLines: null,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            enableIMEPersonalizedLearning: false,
            decoration: const InputDecoration(hintText: '输入消息'),
          ),
        ),
        gap,
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('完成'),
        ),
      ],
    ),
  );
}

class _AiActivityView extends StatefulWidget {
  const _AiActivityView(this.activity);
  final _MobileAiActivity activity;
  @override
  State<_AiActivityView> createState() => _AiActivityViewState();
}

class _AiActivityViewState extends State<_AiActivityView> {
  bool expanded = false;
  @override
  Widget build(BuildContext c) {
    final info = widget.activity;
    final summary = join([
      if (info.thinkingStart != null)
        info.thinkingEnd == null ? '正在思考' : '已完成思考 · ${info.thinkingSeconds} 秒',
      if (info.tools.isNotEmpty) '已调用 ${info.tools.length} 次工具',
    ]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            expanded: expanded,
            child: TonalButton(
              label: summary,
              glyph: expanded ? Glyphs.chevronDown : Glyphs.chevronForward,
              onPressed: () => setState(() => expanded = !expanded),
            ),
          ),
          AnimatedSize(
            duration: c.motionDuration(commonDuration),
            curve: Easing.standard,
            alignment: Alignment.topLeft,
            child: !expanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 0, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (info.thinkingStart != null)
                          muted(c, '思考状态由服务端返回。下方正文为最终回答。'),
                        for (final tool in info.tools.entries)
                          muted(
                            c,
                            '• ${tool.value}${info.returnedTools.contains(tool.key) ? ' · 已返回' : ''}',
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
