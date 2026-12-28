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

class _LawCatalog extends StatelessWidget {
  const _LawCatalog(this.api, {this.casePath});
  final JurionaApi api;
  final String? casePath;

  @override
  Widget build(BuildContext context) =>
      Lookup('搜索法规名称或文号', (query) => _LawResults(api, query, casePath));
}

class _LawResults extends StatefulWidget {
  const _LawResults(this.api, this.query, this.casePath);
  final JurionaApi api;
  final String query;
  final String? casePath;

  @override
  State<_LawResults> createState() => _LawResultsState();
}

class _LawResultsState extends State<_LawResults> {
  final rows = <Json>[];
  int offset = 0;
  bool more = true, loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool refresh = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.get('/laws', {
        'q': widget.query,
        'limit': 30,
        'offset': refresh ? 0 : offset,
      });
      if (!mounted) return;
      final batch = _jsonRows(result['items']);
      setState(() {
        if (refresh) {
          rows.clear();
          offset = 0;
        }
        final seen = rows.map((row) => row['id']).toSet();
        rows.addAll(batch.where((row) => seen.add(row['id'])));
        offset += batch.length;
        more = result['hasMore'] == true && batch.isNotEmpty;
      });
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) => page([
    heading(
      c,
      '法规目录',
      icon(refreshIcon, '刷新法规目录', loading ? null : () => load(refresh: true)),
    ),
    if (widget.casePath == null && apiUser(c)['isAdmin'] == true)
      tile(
        c,
        '同步国家法律法规数据库',
        glyph: refreshIcon,
        tap: () async {
          await showPage(c, '法规目录同步', _LawSync(widget.api));
          load(refresh: true);
        },
      ),
    if (rows.isEmpty && !loading && error == null) muted(c, '暂无匹配法规'),
    for (final row in rows)
      tile(
        c,
        row['title'],
        glyph: lawIcon,
        sub: join([
          row['documentNumber'],
          row['issuingAuthority'],
          _lawValidity(row['validityStatus']),
          if (row['publishedOn'] != null) '公布 ${_lawDate(row['publishedOn'])}',
          if (row['effectiveOn'] != null) '施行 ${_lawDate(row['effectiveOn'])}',
          if (row['originalReady'] == true) '原版可预览',
        ]),
        tap: () {
          final path = widget.casePath;
          if (path == null) {
            readLaw(c, widget.api, row['id']);
          } else {
            guard(c, () async {
              if (await confirm(c, '关联到案件', row['title']) && c.mounted) {
                await widget.api.post(path, {'legalDocumentId': row['id']});
                if (c.mounted) Navigator.pop(c);
              }
            });
          }
        },
      ),
    if (loading) const Center(child: ActivityIndicator()),
    if (error case final message?) ...[
      muted(c, message),
      TonalButton(label: '重试', onPressed: () => load(refresh: true)),
    ] else if (more && !loading)
      TonalButton(label: '加载更多法规', onPressed: load),
  ]);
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
      if (request) {
        attempts = 0;
        await widget.api.post('$path/download', {});
      }
      final row = await widget.api.get(path);
      if (!mounted) return;
      setState(() => details = row);
      final state = (row['original'] as Map?)?['status'];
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
          if (status == 'ready') ...[
            TonalButton(
              label: '预览原版 ${format.toUpperCase()}',
              glyph: Glyphs.eye,
              onPressed: () => showPage(
                c,
                '法规原版',
                _FilePreview(widget.api, '$path/content', '$title.$format'),
              ),
            ),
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
          ] else if (status == 'queued' || status == 'running')
            TonalButton(
              label: '原版准备中 · 刷新状态',
              onPressed: loading
                  ? null
                  : () {
                      attempts = 0;
                      refresh();
                    },
            )
          else if (status == 'not_downloaded' || status == 'failed')
            TonalButton(
              label: status == 'failed' ? '重试下载原版' : '准备法规原版',
              onPressed: loading ? null : () => refresh(request: true),
            ),
          source(c, d['sourceUrl']),
        ],
      ),
      if (loading) const LinearProgressIndicator(),
      if (error case final message?) muted(c, message),
      if (status == 'failed') muted(c, '原版下载失败，可重试或打开官网。'),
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
  Json? job;
  String? id, error;
  Timer? timer;
  bool loading = false;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> queue(Json body) async {
    String? task;
    try {
      final result =
          await widget.api.post('/admin/laws/sync/batch', body) as Json;
      task = result['jobId'] as String?;
    } on DioException catch (e) {
      final result = e.response?.data;
      if (result is! Map || result['code'] != 'FLK_SYNC_IN_PROGRESS') rethrow;
      task = result['jobId'] as String?;
    }
    if (task == null) throw const Failure('未取得同步任务编号，请稍后重试');
    if (!mounted) return;
    setState(() {
      id = task;
      job = null;
    });
    await refresh();
  }

  Future<void> refresh() async {
    if (loading || id == null) return;
    timer?.cancel();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.get('/jobs/$id');
      if (!mounted) return;
      setState(() => job = result);
      if (['queued', 'running'].contains(result['status'])) {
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
    final status = job?['status'];
    final progress = job?['progress'] as Map?;
    return page([
      heading(c, '国家法律法规数据库'),
      muted(c, '目录同步由服务器后台执行，离开页面后仍会继续；需要服务器开启 FLK 同步。'),
      gap,
      CommitButton(
        id == null || status == 'completed' || status == 'failed'
            ? '发起目录同步'
            : '连接正在同步的任务',
        () async {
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
      if (id != null) ...[
        heading(
          c,
          const {
                'queued': '等待同步',
                'running': '正在同步',
                'completed': '同步完成',
                'failed': '同步失败',
              }[status] ??
              '同步任务',
          icon(refreshIcon, '刷新同步状态', refresh),
        ),
        muted(c, '任务编号：$id'),
        if (progress != null)
          Text(
            '已同步 ${progress['pagesSynced'] ?? 0} 页 · ${progress['synced'] ?? 0} 条',
          ),
        if (job?['errorMessage'] case final String message
            when message.isNotEmpty)
          Text(message),
        if (status == 'failed' && progress?['nextPage'] is int)
          CommitButton(
            '从第 ${progress!['nextPage']} 页继续',
            () => queue({
              'q': progress['q'] ?? '',
              'page': progress['nextPage'],
              'pageSize': progress['pageSize'] ?? 100,
            }),
          ),
        if (error case final message?) Text(message),
      ],
    ]);
  }
}
