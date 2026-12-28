part of '../application.dart';

String _lawValidity(Object? value) =>
    const {
      'effective': '现行有效',
      'in_force': '现行有效',
      'valid': '现行有效',
      'expired': '已失效',
      'repealed': '已废止',
      'not_yet_effective': '尚未施行',
      'modified': '已修改',
      'amended': '已修改',
      'unknown': '效力待核实',
    }[value] ??
    value?.toString() ??
    '';

String _lawDate(Object? value) => value?.toString().split('T').first ?? '';

class _LawCatalog extends StatefulWidget {
  const _LawCatalog(this.api, {this.casePath});
  final JurionaApi api;
  final String? casePath;

  @override
  State<_LawCatalog> createState() => _LawCatalogState();
}

class _LawCatalogState extends State<_LawCatalog> {
  static const primaryTypes = ['', '法律', '行政法规', '地方性法规', '司法解释'];
  final types = <String, String>{
    '': '全部',
    '法律': '法律',
    '行政法规': '行政法规',
    '地方性法规': '地方性法规',
    '司法解释': '司法解释',
    '宪法': '宪法',
    '监察法规': '监察法规',
    '自治条例和单行条例': '自治条例和单行条例',
  };
  String type = '';

  void includeTypes(Iterable<String> values) {
    final extra = values
        .where((value) => value.isNotEmpty && !types.containsKey(value))
        .toSet();
    if (extra.isEmpty) return;
    setState(() {
      for (final value in extra) {
        types[value] = value == 'law' ? '法律（旧目录）' : value;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Lookup(
    '搜索法规名称或文号',
    (query) => Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: LayoutBuilder(
            builder: (c, box) {
              final scale = MediaQuery.textScalerOf(c).scale(14) / 14;
              final wide = box.maxWidth >= 410 * scale;
              final main = primaryTypes.take(wide ? 5 : 3).toList();
              if (!main.contains(type)) main[main.length - 1] = type;
              final extra = types.entries
                  .where((entry) => !main.contains(entry.key))
                  .toList();
              return Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: SegmentedControl<String>(
                      segments: [
                        for (final value in main) (value, types[value]!),
                      ],
                      value: type,
                      onChanged: (value) => setState(() => type = value),
                    ),
                  ),
                  PopupAnchor(
                    targetBuilder: (open) => icon(Glyphs.more, '更多法规类别', open),
                    popupBuilder: (_) => PopupMenu(
                      items: [
                        for (final entry in extra)
                          PopupMenuItem(
                            label: entry.value,
                            checked: entry.key == type,
                            onPressed: () => setState(() => type = entry.key),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (type.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 3),
            child: Align(
              alignment: Alignment.centerLeft,
              child: muted(context, '筛选：${types[type]}'),
            ),
          ),
        Expanded(
          child: _LawResults(
            widget.api,
            query,
            widget.casePath,
            type,
            includeTypes,
            key: ValueKey(type),
          ),
        ),
      ],
    ),
  );
}

class _LawResults extends StatefulWidget {
  const _LawResults(
    this.api,
    this.query,
    this.casePath,
    this.type,
    this.onTypes, {
    super.key,
  });
  final JurionaApi api;
  final String query, type;
  final String? casePath;
  final ValueChanged<Iterable<String>> onTypes;

  @override
  State<_LawResults> createState() => _LawResultsState();
}

class _LawResultsState extends State<_LawResults> {
  static const _pageSize = 10;
  List<Json> rows = const [];
  int currentPage = 1;
  bool more = false, loading = false;
  (int, String)? failure;

  @override
  void initState() {
    super.initState();
    load(1);
  }

  Future<void> load(int target) async {
    if (loading) return;
    setState(() {
      loading = true;
      failure = null;
    });
    try {
      final result = await widget.api.get('/laws', {
        'q': widget.query,
        if (widget.type.isNotEmpty) 'documentType': widget.type,
        'limit': _pageSize,
        'offset': (target - 1) * _pageSize,
      });
      if (!mounted) return;
      final batch = _jsonRows(result['items']);
      widget.onTypes(
        batch.map((row) => row['documentType']).whereType<String>(),
      );
      setState(() {
        if (target > currentPage && batch.isEmpty) {
          more = false;
        } else {
          rows = batch;
          currentPage = target;
          more = result['hasMore'] == true && batch.isNotEmpty;
        }
      });
    } catch (e) {
      if (mounted) setState(() => failure = (target, explain(e)));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) => Column(
    children: [
      Expanded(
        child: KeyedSubtree(
          key: ValueKey(currentPage),
          child: page([
            heading(
              c,
              '法规目录',
              icon(
                refreshIcon,
                '刷新法规目录',
                loading ? null : () => load(currentPage),
              ),
            ),
            if (widget.casePath == null && apiUser(c)['isAdmin'] == true)
              tile(
                c,
                '同步国家法律法规数据库',
                glyph: refreshIcon,
                tap: () async {
                  await showPage(c, '法规目录同步', _LawSync(widget.api));
                  if (mounted) load(currentPage);
                },
              ),
            if (rows.isEmpty && !loading && failure == null) muted(c, '暂无匹配法规'),
            for (final row in rows)
              tile(
                c,
                row['title'],
                glyph: lawIcon,
                sub: join([
                  row['documentNumber'],
                  row['documentType'] == 'law' ? '法律' : row['documentType'],
                  row['issuingAuthority'],
                  _lawValidity(row['validityStatus']),
                  if (row['publishedOn'] != null)
                    '公布 ${_lawDate(row['publishedOn'])}',
                  if (row['effectiveOn'] != null)
                    '施行 ${_lawDate(row['effectiveOn'])}',
                  if (row['originalReady'] == true) '原版可预览',
                ]),
                tap: () {
                  final path = widget.casePath;
                  if (path == null) {
                    readLaw(c, widget.api, row['id']);
                  } else {
                    guard(c, () async {
                      if (await confirm(c, '关联到案件', row['title']) &&
                          c.mounted) {
                        await widget.api.post(path, {
                          'legalDocumentId': row['id'],
                        });
                        if (c.mounted) Navigator.pop(c);
                      }
                    });
                  }
                },
              ),
            if (failure case (final target, final message)) ...[
              muted(c, message),
              TonalButton(label: '重试', onPressed: () => load(target)),
            ],
          ]),
        ),
      ),
      if (loading) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 5, 18, 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12,
          children: [
            TonalButton(
              label: '上一页',
              onPressed: !loading && currentPage > 1
                  ? () => load(currentPage - 1)
                  : null,
            ),
            Text(
              '第 $currentPage 页',
              style: AppTextStyle.subheadline.of(c, emphasized: true),
            ),
            TonalButton(
              label: '下一页',
              onPressed: !loading && more ? () => load(currentPage + 1) : null,
            ),
          ],
        ),
      ),
    ],
  );
}

void readLaw(BuildContext c, JurionaApi api, String id) =>
    showPage(c, '法规详情', _LawDetail(api, id));

class _LawDetail extends StatefulWidget {
  const _LawDetail(this.api, this.id);
  final JurionaApi api;
  final String id;

  @override
  State<_LawDetail> createState() => _LawDetailState();
}

class _LawDetailState extends State<_LawDetail> {
  String get path => '/laws/${widget.id}';
  Json? details;
  String? error;
  Timer? timer;
  bool loading = false;
  bool firstLoad = true;
  int attempts = 0;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh({bool request = false}) async {
    if (loading) return;
    timer?.cancel();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final row = await widget.api.get(path);
      if (!mounted) return;
      setState(() => details = row);
      var state = (row['original'] as Map?)?['status'];
      final download =
          (firstLoad || request) &&
          (state == 'not_downloaded' || state == 'failed');
      firstLoad = false;
      if (download) {
        attempts = 0;
        final original = await widget.api.post('$path/download', {});
        if (!mounted) return;
        if (original is! Json || original['status'] is! String) {
          throw const Failure('服务器未返回法规原版状态');
        }
        setState(() => details = {...row, 'original': original});
        state = original['status'];
      }
      if ((state == 'queued' || state == 'running') && attempts++ < 30) {
        timer = Timer(const Duration(seconds: 3), refresh);
      }
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = details;
    if (d == null) {
      return Center(
        child: error == null
            ? const ActivityIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error!),
                  TextButton(onPressed: refresh, child: const Text('重试')),
                ],
              ),
      );
    }
    final original = d['original'] as Map?;
    final status = original?['status'];
    final format = original?['format'] == 'docx' ? 'docx' : 'pdf';
    final title = d['title'] as String;
    return page([
      heading(c, title),
      muted(
        c,
        join([
          d['issuingAuthority'],
          d['documentNumber'],
          _lawValidity(d['validityStatus']),
        ]),
      ),
      if (d['publishedOn'] != null || d['effectiveOn'] != null)
        muted(
          c,
          join([
            if (d['publishedOn'] != null) '公布 ${_lawDate(d['publishedOn'])}',
            if (d['effectiveOn'] != null) '施行 ${_lawDate(d['effectiveOn'])}',
          ]),
        ),
      if (d['sourceVersionId'] != null)
        muted(c, '官网版本：${d['sourceVersionId']}'),
      gap,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          source(c, d['sourceUrl']),
          if (status == 'ready')
            TonalButton(
              label: '保存原版到本机',
              onPressed: () => guard(
                c,
                () => _saveRemoteFile(
                  c,
                  widget.api,
                  '$path/content',
                  '$title.$format',
                  format == 'pdf' ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                ),
              ),
            ),
        ],
      ),
      gap,
      if (status == 'ready')
        _FilePreview(
          widget.api,
          '$path/content',
          '$title.$format',
          inline: true,
        )
      else ...[
        if (loading || status == 'queued' || status == 'running')
          muted(c, '正在准备法规原版…'),
        if (loading) const LinearProgressIndicator(),
        if (status == 'queued' || status == 'running')
          TonalButton(
            label: '刷新状态',
            onPressed: loading
                ? null
                : () {
                    attempts = 0;
                    refresh();
                  },
          )
        else if (!loading && (status == 'not_downloaded' || status == 'failed'))
          TonalButton(label: '重试下载原版', onPressed: () => refresh(request: true)),
        if (error case final message?)
          muted(c, message)
        else if (status == 'failed' && !loading)
          muted(c, '原版下载失败，可重试或打开官网。')
        else if (status == 'unavailable')
          muted(c, '暂无可下载的官方原版。'),
      ],
      gap,
      if (d['summary'] case final String summary when summary.isNotEmpty)
        SelectableText(summary),
      for (final article in _jsonRows(d['articles'])) ...[
        heading(c, join([article['articleNumber'], article['heading']])),
        SelectableText(article['content'] ?? ''),
      ],
    ]);
  }
}

class _LawSync extends StatefulWidget {
  const _LawSync(this.api);
  final JurionaApi api;
  @override
  State<_LawSync> createState() => _LawSyncState();
}

class _LawSyncState extends State<_LawSync> {
  Json? snapshot;
  String? error;
  Timer? timer;
  bool loading = false, submitting = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> queue(Json body) async {
    if (loading || submitting) return;
    timer?.cancel();
    setState(() => submitting = true);
    try {
      try {
        final result =
            await widget.api.post('/admin/laws/sync/batch', body) as Json;
        if (mounted) {
          setState(() => snapshot = {...?snapshot, 'latestJob': result});
        }
      } on DioException catch (e) {
        final result = e.response?.data;
        if (result is! Map || result['code'] != 'FLK_SYNC_IN_PROGRESS') rethrow;
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
    if (mounted) await refresh();
  }

  Future<void> refresh() async {
    if (loading || submitting) return;
    timer?.cancel();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.get('/admin/laws/sync/status');
      if (!mounted) return;
      setState(() => snapshot = result);
      if ([
        'queued',
        'running',
      ].contains((result['latestJob'] as Map?)?['status'])) {
        timer = Timer(const Duration(seconds: 4), refresh);
      }
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final job = snapshot?['latestJob'] as Map?;
    final status = job?['status'];
    final progress = job?['progress'] as Map?;
    final active = status == 'queued' || status == 'running';
    final busy = loading || submitting;
    final localTotal = snapshot?['localTotal'];
    final synced = progress?['synced'] as int? ?? 0;
    final total = progress?['total'] as int?;
    final nextPage = progress?['nextPage'] as int?;
    return page([
      heading(
        c,
        '国家法律法规数据库',
        icon(refreshIcon, '刷新同步状态', busy ? null : refresh),
      ),
      muted(c, '目录同步由服务器后台执行，离开页面后仍会继续。'),
      gap,
      if (localTotal is int)
        panel(
          c,
          Text('已入库 $localTotal 个法规版本', style: AppTextStyle.headline.of(c)),
        ),
      if (loading && snapshot == null) const LinearProgressIndicator(),
      if (error case final message?) ...[gap, Text(message)],
      if (snapshot != null && !active) ...[
        gap,
        TonalButton(
          label: '发起目录同步',
          onPressed: busy
              ? null
              : () async {
                  await edit(
                    c,
                    '同步法规目录',
                    const [
                      Field('q', '关键词', hint: '留空同步全部目录'),
                      Field('page', '起始页', initial: '1', required: true),
                    ],
                    (body) async {
                      final page = int.tryParse(body['page']);
                      if (page == null || page < 1 || page > 10000) {
                        throw const Failure('起始页必须在 1–10000 之间');
                      }
                      await queue({
                        'q': body['q'] ?? '',
                        'page': page,
                        'pageSize': 100,
                      });
                    },
                    submit: '提交同步',
                  );
                },
        ),
      ],
      if (snapshot != null && job == null) ...[gap, muted(c, '暂无批量同步记录')],
      if (job != null) ...[
        heading(
          c,
          const {
                'queued': '等待同步',
                'running': '正在同步',
                'completed': '同步完成',
                'failed': '同步失败',
              }[status] ??
              '同步任务',
        ),
        muted(c, '任务编号：${job['jobId']}'),
        if (job['createdAt'] != null)
          muted(c, '发起时间：${timeOf(job['createdAt'])}'),
        if (job['completedAt'] != null)
          muted(c, '完成时间：${timeOf(job['completedAt'])}'),
        gap,
        if (progress != null)
          Text(
            '本次已处理 ${progress['pagesSynced'] ?? 0} 页 · $synced${total == null ? '' : ' / $total'} 条',
          ),
        if (job['lastSyncedPage'] case final int last)
          muted(c, '最后成功页：第 $last 页'),
        if (active && nextPage != null) muted(c, '当前进度：第 $nextPage 页'),
        if (progress?['q'] case final String query when query.isNotEmpty)
          muted(c, '关键词：$query'),
        if (job['errorMessage'] case final String message
            when message.isNotEmpty)
          Text(message),
        if (job['canResume'] == true && nextPage != null)
          TonalButton(
            label: '从第 $nextPage 页继续同步',
            onPressed: busy
                ? null
                : () => guard(
                    c,
                    () => queue({
                      'q': progress?['q'] ?? '',
                      'page': nextPage,
                      'pageSize': progress?['pageSize'] ?? 100,
                    }),
                  ),
          ),
      ],
    ]);
  }
}
