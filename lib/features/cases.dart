part of '../application.dart';

Future<bool> caseForm(
  BuildContext c,
  JurionaApi api, {
  Json? x,
  bool bottomSheet = false,
}) => edit(
  c,
  x == null ? '新建案件' : '编辑案件',
  [
    const Field('title', '案件名称', required: true),
    const Field('cause', '案由'),
    const Field('businessType', '业务类型', choices: kinds, initial: 'litigation'),
    const Field('stage', '阶段', choices: stages, initial: 'intake'),
    const Field('courtName', '法院'),
    if (x == null || x.containsKey('privateNotes'))
      const Field('privateNotes', '私人备注', lines: 4),
  ],
  (b) async {
    await api.request(
      x == null ? 'POST' : 'PATCH',
      x == null ? '/cases' : '/cases/${x['id']}',
      data: b,
    );
  },
  bottomSheet: bottomSheet,
  initial: x ?? {},
);
Widget caseTile(
  BuildContext c,
  Json x,
  VoidCallback tap, {
  bool selected = false,
}) => tile(
  c,
  x['title'],
  sub: join([x['cause'], x['courtName'], stages[x['stage']]]),
  glyph: caseIcon,
  tap: tap,
  selected: selected,
  end: muted(c, x['status'] == 'closed' ? '已结案' : '在办'),
);

class Cases extends StatefulWidget {
  const Cases(this.api, {super.key});
  final JurionaApi api;
  @override
  State<Cases> createState() => _CasesState();
}

class _CasesState extends State<Cases> {
  String? selected;
  String status = '';
  int revision = 0;
  void reload() {
    if (mounted) {
      setState(() => revision++);
    }
  }

  @override
  Widget build(BuildContext context) => Lookup(
    '搜索案件名称或案由',
    (q) => Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: SegmentedControl<String>(
                  segments: const [
                    ('', '全部'),
                    ('active', '在办'),
                    ('closed', '结案'),
                  ],
                  value: status,
                  onChanged: (v) => setState(() => status = v),
                ),
              ),
              const SizedBox(width: 8),
              TonalButton(
                label: '新建案件',
                onPressed: () async {
                  if (await caseForm(context, widget.api)) {
                    reload();
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: Remote(
            () => widget.api.items('/cases', {'q': q, 'status': status}),
            (c, rows, refresh) {
              if (rows.isEmpty) {
                return const Center(child: Text('暂无匹配案件'));
              }
              return LayoutBuilder(
                builder: (c, box) {
                  final split = !ViewScope.isMobileOf(c) && box.maxWidth >= 720;
                  final id = rows.any((x) => x['id'] == selected)
                      ? selected!
                      : rows.first['id'] as String;
                  final list = page([
                    for (final x in rows)
                      caseTile(c, x, () async {
                        if (split) {
                          setState(() => selected = x['id']);
                        } else {
                          await showPage(
                            c,
                            '案件详情',
                            CaseDetail(widget.api, x['id']),
                          );
                          refresh();
                        }
                      }, selected: split && x['id'] == id),
                  ]);
                  if (!split) {
                    return list;
                  }
                  return Row(
                    children: [
                      SizedBox(
                        width: math.min(380, box.maxWidth * .4),
                        child: list,
                      ),
                      Expanded(
                        child: CaseDetail(
                          widget.api,
                          id,
                          key: ValueKey(id),
                          changed: refresh,
                        ),
                      ),
                    ],
                  );
                },
              );
            },
            key: ValueKey('$revision/$status'),
          ),
        ),
      ],
    ),
  );
}

class CaseDetail extends StatelessWidget {
  const CaseDetail(this.api, this.id, {super.key, this.changed});
  final JurionaApi api;
  final String id;
  final VoidCallback? changed;
  @override
  Widget build(BuildContext context) {
    final url = '/cases/$id';
    return Remote(() => api.get(url), (c, x, refresh) {
      final owner = x['ownerId'] == apiUser(c)['id'];
      void reload() {
        if (changed != null) {
          changed!();
        } else {
          refresh();
        }
      }

      return page([
        Text(x['title'], style: AppTextStyle.title2.of(c, emphasized: true)),
        gap,
        muted(
          c,
          join([
            kinds[x['businessType']],
            stages[x['stage']],
            x['status'] == 'closed' ? '已结案' : '在办',
            owner ? '本人主办' : '协作案件',
          ]),
        ),
        gap,
        panel(
          c,
          SelectableText(
            '案由：${x['cause'] ?? ''}\n法院：${x['courtName'] ?? ''}${owner ? '\n私人备注：${x['privateNotes'] ?? ''}' : ''}',
          ),
        ),
        gap,
        if (owner)
          Wrap(
            spacing: 8,
            children: [
              TonalButton(
                label: '编辑案件',
                onPressed: () async {
                  if (await caseForm(c, api, x: x)) {
                    reload();
                  }
                },
              ),
              if (x['status'] != 'closed')
                TonalButton(
                  label: '结案',
                  onPressed: () => guard(c, () async {
                    if (await confirm(c, '确认结案', x['title'])) {
                      await api.post('$url/close', {});
                      reload();
                    }
                  }),
                ),
            ],
          ),
        heading(c, '办案资料'),
        for (final entry in const {
          'matters': '办理事项',
          'parties': '当事人',
          'documents': '案件材料',
          'collaborators': '案件协作',
          'law-links': '关联法规',
        }.entries)
          if (owner || entry.key != 'collaborators')
            tile(
              c,
              entry.value,
              tap: () => showPage(
                c,
                entry.value,
                entry.key == 'documents'
                    ? CaseDocuments(api, url, owner)
                    : CaseRecords(api, url, entry.key, owner),
              ),
            ),
        tile(
          c,
          '日程待办',
          glyph: calendarIcon,
          tap: () => showPage(c, '日程待办', Planner(api, caseId: id)),
        ),
        tile(
          c,
          '利益冲突检查',
          glyph: Glyphs.search,
          tap: () => conflict(c, api, id),
        ),
      ]);
    });
  }
}

class CaseRecords extends StatelessWidget {
  const CaseRecords(this.api, this.root, this.kind, this.owner, {super.key});
  final JurionaApi api;
  final String root, kind;
  final bool owner;
  @override
  Widget build(BuildContext context) {
    final path = '$root/$kind';
    return Remote(() => api.items(path), (c, rows, reload) {
      Future<void> modify([Json? row]) async {
        if (kind == 'law-links') {
          await showPage(c, '选择法规', Library(api, 'laws', casePath: path));
          reload();
          return;
        }
        final fields = switch (kind) {
          'matters' => const [
            Field('title', '事项名称', required: true),
            Field('matterType', '类型', choices: kinds, initial: 'other'),
            Field('dueDate', '截止日期', date: true),
            Field('status', '进度', choices: statuses, initial: 'pending'),
          ],
          'parties' => const [
            Field('name', '姓名或名称', required: true),
            Field('partyRole', '诉讼地位', required: true),
          ],
          _ => const [
            Field('email', '协作者登录邮箱', required: true),
            Field(
              'canDownloadDocuments',
              '允许下载共享材料',
              choices: {'false': '否', 'true': '是'},
              initial: 'false',
            ),
          ],
        };
        if (await edit(c, row == null ? '新增记录' : '编辑记录', fields, (b) async {
          if (kind == 'collaborators') {
            b['canDownloadDocuments'] = b['canDownloadDocuments'] == 'true';
          }
          await api.request(
            row == null ? 'POST' : 'PATCH',
            row == null ? path : '$path/${row['id']}',
            data: b,
          );
        }, initial: row ?? {})) {
          reload();
        }
      }

      return page([
        Row(
          children: [
            if (owner)
              TonalButton(
                label: kind == 'law-links' ? '关联法规' : '新增',
                glyph: plusIcon,
                onPressed: () => guard(c, () => modify()),
              ),
            const Spacer(),
            icon(refreshIcon, '刷新', reload),
          ],
        ),
        gap,
        if (rows.isEmpty) muted(c, '暂无记录'),
        for (final x in rows)
          switch (kind) {
            'collaborators' => tile(
              c,
              x['displayName'],
              sub: x['email'],
              end: TextButton(
                onPressed: () => guard(c, () async {
                  if (await confirm(c, '撤销协作', x['email'], danger: true)) {
                    await api.request('DELETE', '$path/${x['userId']}');
                    reload();
                  }
                }),
                child: const Text('撤销'),
              ),
            ),
            'law-links' => tile(
              c,
              x['title'],
              sub: x['reason'],
              tap: () => readLaw(c, api, x['legalDocumentId']),
            ),
            _ => tile(
              c,
              x['name'] ?? x['title'],
              sub: join([
                x['partyRole'],
                statuses[x['status']],
                x['dueDate'],
                x['transcript'],
              ]),
              tap: owner ? () => modify(x) : null,
            ),
          },
      ]);
    });
  }
}

class CaseDocuments extends StatelessWidget {
  const CaseDocuments(
    this.api,
    this.root,
    this.owner, {
    this.folder,
    super.key,
  });
  final JurionaApi api;
  final String root;
  final bool owner;
  final Json? folder;

  String get _foldersPath => '$root/document-folders';

  Future<List<Json>?> _folders() async {
    if (folder != null) return const [];
    try {
      return await api.items(_foldersPath);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = '$root/documents';
    final folderId = folder?['id'] as String?;
    return Remote(() => (api.items(path), _folders()).wait, (c, data, reload) {
      final (documents, folders) = data;
      final rows = documents.where(
        (doc) => folders == null || doc['folderId'] == folderId,
      );
      return page([
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TonalButton(
                    label: '上传材料',
                    glyph: plusIcon,
                    onPressed: () => guard(
                      c,
                      () => upload(
                        c,
                        api,
                        path,
                        reload,
                        owner: owner,
                        folderId: folderId,
                      ),
                    ),
                  ),
                  if (folder == null && folders != null)
                    TonalButton(
                      label: '新建文件夹',
                      glyph: _documentFolderGlyph,
                      onPressed: () async {
                        if (await edit(
                          c,
                          '新建文件夹',
                          const [Field('name', '文件夹名称', required: true)],
                          (body) async => await api.post(_foldersPath, body),
                          note: '文件夹名称对有权查看本案的成员可见；材料仍按各自权限显示。',
                        )) {
                          reload();
                        }
                      },
                    ),
                ],
              ),
            ),
            icon(refreshIcon, '刷新', reload),
          ],
        ),
        gap,
        if (folders == null) muted(c, '当前服务器版本不支持材料文件夹'),
        for (final item in folders ?? const <Json>[])
          tile(
            c,
            item['name'],
            glyph: _documentFolderGlyph,
            tap: () => showPage(
              c,
              item['name'],
              CaseDocuments(api, root, owner, folder: item),
            ),
          ),
        if (rows.isEmpty && (folders?.isEmpty ?? true)) muted(c, '暂无材料'),
        for (final row in rows)
          documentTile(
            c,
            api,
            row,
            reload,
            () => guard(
              c,
              () => upload(c, api, path, reload, document: row, owner: owner),
            ),
            owner,
          ),
      ]);
    });
  }
}

const _documentFolderGlyph = Glyph([
  GlyphPath(
    'M2 7Q2 5 4 5H10L12 8H20Q22 8 22 10V18Q22 20 20 20H4Q2 20 2 18Z',
    role: GlyphRole.line,
  ),
]);

Future<void> upload(
  BuildContext c,
  JurionaApi api,
  String path,
  VoidCallback reload, {
  Json? document,
  bool owner = true,
  String? folderId,
}) async {
  final file = await openFile();
  if (file == null || !c.mounted) {
    return;
  }
  final avatar = path == '/me/avatar';
  if (await edit(
    c,
    avatar
        ? '更换头像'
        : document == null
        ? '上传材料'
        : '上传新版本',
    [
      if (!avatar && document == null) ...[
        Field('title', '材料标题', initial: file.name, required: true),
        Field(
          'visibility',
          '可见范围',
          initial: owner ? 'private' : 'shared',
          choices: {if (owner) 'private': '仅本人', 'shared': '案件共享'},
        ),
        if (owner)
          const Field(
            'downloadAllowed',
            '允许协作者下载',
            initial: 'false',
            choices: {'false': '否', 'true': '是'},
          ),
      ],
    ],
    (b) async {
      await api.request(
        avatar ? 'PUT' : 'POST',
        document == null ? path : '/documents/${document['id']}/versions',
        data: FormData.fromMap({
          ...b,
          'folderId': ?folderId,
          'file': await MultipartFile.fromFile(file.path, filename: file.name),
        }),
      );
    },
    note: file.name,
    submit: '确认上传',
  )) {
    reload();
  }
}

Widget documentTile(
  BuildContext c,
  JurionaApi api,
  Json x,
  VoidCallback reload,
  VoidCallback version,
  bool caseOwner,
) {
  final v = x['latestVersion'] as Json;
  final own = x['ownerId'] == apiUser(c)['id'];
  final canRead = attachmentCandidate(x, apiUser(c)['id'], caseOwner);
  final title = x['title'] as String;
  return tile(
    c,
    title,
    glyph: lawIcon,
    titleWidget: own
        ? _DocumentName(api, x, reload, key: ValueKey(x['id']))
        : null,
    sub: join([
      v['filename'],
      'v${v['versionNumber']}',
      {'passed': '已通过', 'failed': '扫描失败', 'pending': '扫描中'}[v['scanStatus']],
    ]),
    tap: () async {
      await showPage(
        c,
        '案件材料',
        Builder(
          builder: (ctx) => page([
            heading(ctx, title),
            muted(
              ctx,
              join([v['filename'], v['contentType'], '${v['byteSize']} 字节']),
            ),
            gap,
            if (canRead) ...[
              if (previewType(v) != null)
                tile(
                  ctx,
                  '在线预览',
                  glyph: Glyphs.eye,
                  tap: () => showPage(ctx, title, Preview(api, x)),
                ),
              CommitButton('下载到本机', () => _downloadDocument(ctx, api, x, v)),
            ] else
              muted(ctx, '材料未通过扫描或无下载权限。'),
            if (own) ...[
              gap,
              tile(
                ctx,
                '上传新版本',
                glyph: plusIcon,
                tap: () {
                  Navigator.pop(ctx);
                  version();
                },
              ),
              if (caseOwner)
                tile(
                  ctx,
                  '共享权限',
                  glyph: settingsIcon,
                  tap: () async {
                    final ok = await edit(
                      ctx,
                      '材料权限',
                      const [
                        Field(
                          'visibility',
                          '可见范围',
                          choices: {'private': '仅本人', 'shared': '案件共享'},
                        ),
                        Field(
                          'downloadAllowed',
                          '允许协作者下载',
                          choices: {'true': '允许', 'false': '禁止'},
                        ),
                      ],
                      (b) async {
                        b['downloadAllowed'] =
                            b['visibility'] == 'shared' &&
                            b['downloadAllowed'] == 'true';
                        await api.request(
                          'PATCH',
                          '/documents/${x['id']}',
                          data: b,
                        );
                      },
                      initial: x,
                      note: '协作者还需具有该案件的下载授权。',
                    );
                    if (ok && ctx.mounted) Navigator.pop(ctx);
                  },
                ),
            ],
          ]),
        ),
      );
      reload();
    },
  );
}

class _DocumentName extends StatefulWidget {
  const _DocumentName(this.api, this.document, this.reload, {super.key});
  final JurionaApi api;
  final Json document;
  final VoidCallback reload;

  @override
  State<_DocumentName> createState() => _DocumentNameState();
}

class _DocumentNameState extends State<_DocumentName> {
  final input = TextEditingController();
  bool editing = false, saving = false;
  String? error;

  String get title => widget.document['title'] as String;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    final name = input.text.trim();
    if (name.isEmpty) {
      setState(() => error = '请输入材料名称');
      return;
    }
    if (name == title) {
      setState(() => editing = false);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.request(
        'PATCH',
        '/documents/${widget.document['id']}',
        data: {'title': name},
      );
      if (!mounted) return;
      setState(() {
        widget.document['title'] = name;
        editing = false;
        saving = false;
      });
      widget.reload();
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = explain(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (editing) ...[
        Expanded(
          child: TextField(
            controller: input,
            autofocus: true,
            enabled: !saving,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => save(),
            decoration: InputDecoration(errorText: error),
          ),
        ),
        icon(Glyphs.check, '保存名称', saving ? null : save),
        icon(
          Glyphs.close,
          '取消改名',
          saving ? null : () => setState(() => editing = false),
        ),
      ] else ...[
        Flexible(
          child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        icon(_writeGlyph, '重命名材料：$title', () {
          input.value = TextEditingValue(
            text: title,
            selection: TextSelection(baseOffset: 0, extentOffset: title.length),
          );
          setState(() {
            error = null;
            editing = true;
          });
        }),
      ],
    ],
  );
}

Future<void> _downloadDocument(
  BuildContext c,
  JurionaApi api,
  Json doc,
  Json version,
) async {
  final original = version['filename'].toString().split(RegExp(r'[/\\]')).last;
  var name = String.fromCharCodes((doc['title'] as String).runes.take(60))
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .trim()
      .replaceFirst(RegExp(r'[. ]+$'), '');
  if (name.isEmpty) name = '材料';
  final extension = RegExp(r'\.[A-Za-z0-9]{1,16}$').firstMatch(original)?[0];
  if (extension != null &&
      !name.toLowerCase().endsWith(extension.toLowerCase())) {
    name += extension;
  }
  final mobile = Platform.isAndroid || Platform.isIOS;
  final location = mobile ? null : await getSaveLocation(suggestedName: name);
  if ((!mobile && location == null) || !c.mounted) return;

  final bytes = await api.request(
    'GET',
    '/documents/${doc['id']}/content',
    type: ResponseType.bytes,
  ) as Uint8List;
  if (!c.mounted) return;
  if (mobile) {
    final cache = await getTemporaryDirectory();
    final work = await cache.createTemp('juriona-export-');
    try {
      final file = await File('${work.path}/$name').writeAsBytes(bytes);
      if (!c.mounted) return;
      final saved = await const MethodChannel('juriona/document_export')
          .invokeMethod<bool>('save', {
            'path': file.path,
            'name': name,
            'mimeType': version['contentType'] ?? 'application/octet-stream',
          });
      if (saved != true || !c.mounted) return;
    } finally {
      try {
        await work.delete(recursive: true);
      } on FileSystemException {
        // A cache cleanup failure does not invalidate the saved copy.
      }
    }
  } else {
    await XFile.fromData(bytes).saveTo(location!.path);
  }
  if (c.mounted) await notify(c, '已保存到本机');
}

String? previewType(Json v) {
  final ext = v['filename'].toString().toLowerCase().split('.').last;
  if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'].contains(ext)) {
    return 'image';
  }
  if (['txt', 'md', 'csv', 'json', 'log'].contains(ext)) return 'text';
  return null;
}

class Preview extends StatelessWidget {
  const Preview(this.api, this.document, {super.key});
  final JurionaApi api;
  final Json document;
  @override
  Widget build(BuildContext context) {
    final v = document['latestVersion'] as Json;
    return Remote(
      () async {
        if (v['scanStatus'] != 'passed' ||
            (v['byteSize'] ?? 0) > 12 * 1024 * 1024) {
          throw const Failure('仅支持预览扫描通过且不超过 12 MiB 的文件');
        }
        return await api.request(
          'GET',
          '/documents/${document['id']}/content',
          type: ResponseType.bytes,
        ) as Uint8List;
      },
      (c, bytes, _) => previewType(v) == 'image'
          ? InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: Image.memory(
                  bytes,
                  cacheWidth: 1800,
                  errorBuilder: (_, _, _) => const Text('无法解码图片'),
                ),
              ),
            )
          : page([SelectableText(utf8.decode(bytes, allowMalformed: true))]),
    );
  }
}
