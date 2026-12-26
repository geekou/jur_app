part of '../application.dart';

enum _AttachmentSource { camera, gallery, file, caseDocument }

class _TemporaryAiFile {
  const _TemporaryAiFile(this.id, this.expiresAt);
  final String id;
  final DateTime expiresAt;

  bool get valid => expiresAt.isAfter(DateTime.now());
}

const _maxAiFile = 8 * 1024 * 1024;
const _maxAiTotal = 24 * 1024 * 1024;
final _aiExtensions = RegExp(
  r'\.(jpe?g|png|gif|webp|pdf|docx|pptx|xlsx|txt|md|csv|json|heic|heif)$',
  caseSensitive: false,
);

class _CaseAiFile {
  const _CaseAiFile(this.name, this.purpose, this.versionId);
  final String name, purpose, versionId;
}

bool _isApproved(Json file, String versionId) =>
    file['versionId'] == versionId &&
    (DateTime.tryParse('${file['expiresAt']}')?.isAfter(DateTime.now()) ??
        true);

const _cameraGlyph = Glyph([
  GlyphBox(2, 6, 22, 20, 3, role: GlyphRole.line),
  GlyphCircle(12, 13, 4, role: GlyphRole.line),
  GlyphPath('M8 6L9 3H15L16 6', role: GlyphRole.line),
]);
const _photoGlyph = Glyph([
  GlyphBox(2, 3, 22, 21, 3, role: GlyphRole.line),
  GlyphCircle(8, 8, 2),
  GlyphPath('M3 18L9 12L13 16L17 11L21 16', role: GlyphRole.line),
]);

bool _isChatImage(String name) => RegExp(
  r'\.(jpg|jpeg|png|webp|gif|heic|heif)$',
  caseSensitive: false,
).hasMatch(name);

extension _AiAttachments on _AiState {
  Future<List<String>> uploadTemporaryFiles(
    _MobileAiDraft draft,
    CancelToken token,
  ) async {
    final prepared = <(XFile, int, Uint8List?)>[];
    var total = 0;
    for (final file in draft.files) {
      if (token.isCancelled) throw const Failure('已停止');
      if (!_aiExtensions.hasMatch(file.name)) {
        throw Failure('「${file.name}」的格式不支持作为 AI 附件');
      }
      final length = await file.length();
      if (length <= 0 || length > _maxAiFile) {
        throw Failure('「${file.name}」必须为非空文件，且不能超过 8 MiB');
      }
      final convert = RegExp(
        r'\.hei[cf]$',
        caseSensitive: false,
      ).hasMatch(file.name);
      final image = convert ? await _photoAsPng(file) : null;
      final size = image?.length ?? length;
      total += size;
      if (size > _maxAiFile || total > _maxAiTotal) {
        throw const Failure('单个附件不能超过 8 MiB，临时附件合计不能超过 24 MiB');
      }
      prepared.add((file, size, image));
    }
    final ids = <String>[];
    for (final (index, (file, size, image)) in prepared.indexed) {
      if (token.isCancelled) throw const Failure('已停止');
      var uploaded = draft.uploaded[file];
      if (uploaded == null || !uploaded.valid) {
        final part = image == null
            ? await MultipartFile.fromFile(file.path, filename: file.name)
            : MultipartFile.fromBytes(
                image,
                filename: '${file.name.substring(0, file.name.length - 5)}.png',
                contentType: DioMediaType('image', 'png'),
              );
        if (part.length != size) throw Failure('「${file.name}」已变化，请重新选择');
        final response = await api.request(
          'POST',
          '/ai/attachments',
          data: FormData.fromMap({'confirmed': 'true', 'file': part}),
          cancel: token,
          onSendProgress: (sent, total) {
            if (mounted && total > 0 && !token.isCancelled) {
              updateMobile(
                () => attachmentProgress =
                    (index + sent / total) / prepared.length,
              );
            }
          },
        );
        final id = response is Map ? response['id'] : null;
        final expires = response is Map
            ? DateTime.tryParse('${response['expiresAt']}')
            : null;
        if (id is! String || id.isEmpty || expires == null) {
          throw const Failure('后端未返回有效的临时附件编号');
        }
        uploaded = _TemporaryAiFile(id, expires);
        draft.uploaded[file] = uploaded;
      }
      ids.add(uploaded.id);
      if (mounted) {
        updateMobile(() => attachmentProgress = (index + 1) / prepared.length);
      }
    }
    return ids;
  }

  Future<void> removeLocalFile(_MobileAiDraft draft, XFile file) async {
    final uploaded = draft.uploaded.remove(file);
    updateMobile(() => draft.files.remove(file));
    if (uploaded == null || !uploaded.valid) return;
    await guard(context, () async {
      try {
        await api.request('DELETE', '/ai/attachments/${uploaded.id}');
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) {
          throw const Failure('附件已从草稿移除；远端引用将在有效期结束后清理。');
        }
      }
    });
  }

  Future<void> recoverCameraFiles() async {
    if (!Platform.isAndroid) return;
    try {
      final lost = await ImagePicker().retrieveLostData();
      if (!mounted || lost.isEmpty) return;
      if (lost.files case final files?) {
        final draft = mobileDrafts.putIfAbsent((
          agent: false,
          id: null,
        ), _MobileAiDraft.new);
        updateMobile(() => draft.files.addAll(files.take(10)));
      } else if (lost.exception case final exception?) {
        updateMobile(() => error = explain(exception));
      }
    } on MissingPluginException {
      // The Android picker is unavailable when running Flutter widget tests.
    } catch (e) {
      if (mounted) updateMobile(() => error = explain(e));
    }
  }

  Future<void> prepareCaseFiles(_MobileAiDraft draft, CancelToken token) async {
    final caseId = conversations.caseId;
    final (documents, external) = await (
      api.items('/cases/$caseId/documents'),
      api.items('/ai/external-files'),
    ).wait;
    if (!mounted) return;
    if (token.isCancelled) throw const Failure('已停止');
    final files = draft.caseFiles.entries.toList();
    for (final (index, entry) in files.indexed) {
      if (token.isCancelled) throw const Failure('已停止');
      final file = entry.value;
      final current = documents
          .where((doc) => doc['id'] == entry.key)
          .firstOrNull?['latestVersion'];
      if (current is! Map ||
          current['id'] != file.versionId ||
          current['scanStatus'] != 'passed') {
        throw Failure('「${file.name}」的版本或权限已变化，请移除后重新选择。');
      }
      if (!external.any((item) => _isApproved(item, file.versionId))) {
        final result = await api.post(
          '/ai/documents/${entry.key}/external-file',
          {'confirmed': true, 'purpose': file.purpose},
          cancel: token,
        );
        if (result is! Map || result['versionId'] != file.versionId) {
          throw Failure('「${file.name}」的版本已变化，请重新选择。');
        }
      }
      if (!mounted) return;
      updateMobile(() => attachmentProgress = (index + 1) / files.length);
    }
  }

  void addAttachment() => guard(context, () async {
    final c = context;
    final key = conversations.key;
    final caseId = conversations.caseId;
    FocusScope.of(c).unfocus();
    final source = await showSheet<_AttachmentSource>(
      context: c,
      props: const SheetProps(detents: [.52, .8]),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(ctx, '添加附件'),
            for (final (value, title, glyph) in const [
              (_AttachmentSource.camera, '拍照', _cameraGlyph),
              (_AttachmentSource.gallery, '从相册选择', _photoGlyph),
              (_AttachmentSource.file, '选择文件', lawIcon),
            ])
              tile(
                ctx,
                title,
                glyph: glyph,
                tap: () => Navigator.pop(ctx, value),
              ),
            if (key.agent)
              tile(
                ctx,
                '从案件材料中选择',
                glyph: caseIcon,
                sub: caseId == null ? '请先关联案件' : '仅支持通过扫描且有权外发的材料',
                tap: caseId == null
                    ? null
                    : () => Navigator.pop(ctx, _AttachmentSource.caseDocument),
              ),
            muted(ctx, '本地照片和文件先保存在草稿中，不会自动上传或存入案件。'),
          ],
        ),
      ),
    );
    if (!c.mounted || source == null || key != conversations.key || busy) {
      return;
    }
    updateMobile(() => preparing = true);
    try {
      if (source == _AttachmentSource.caseDocument) {
        final result = await showPage<(String, _CaseAiFile)>(
          c,
          '选择案件材料',
          _AiCaseMaterials(api, caseId!, apiUser(c)['id']),
        );
        if (mounted && result != null && key == conversations.key) {
          mobileDraft.caseFiles[result.$1] = result.$2;
        }
        return;
      }
      final picker = ImagePicker();
      final files = switch (source) {
        _AttachmentSource.camera => [
          ?(await picker.pickImage(
            source: ImageSource.camera,
            maxWidth: 2048,
            maxHeight: 2048,
            imageQuality: 86,
          )),
        ],
        _AttachmentSource.gallery => await picker.pickMultiImage(
          maxWidth: 2048,
          maxHeight: 2048,
          imageQuality: 86,
          requestFullMetadata: false,
        ),
        _ => await openFiles(),
      };
      if (!mounted || key != conversations.key) return;
      retainLocalFiles(files);
    } finally {
      if (mounted) updateMobile(() => preparing = false);
    }
  });

  void retainLocalFiles(List<XFile> files) {
    if (files.isEmpty) return;
    final draft = mobileDraft;
    updateMobile(() {
      for (final file in files) {
        if (draft.files.length >= 10) break;
        if (!draft.files.any((previous) => previous.path == file.path)) {
          draft.files.add(file);
        }
      }
    });
  }

  Widget attachmentStrip(_MobileAiDraft draft, bool locked) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          spacing: 8,
          children: [
            for (final file in draft.files)
              attachmentCard(
                file.name,
                locked ? null : () => removeLocalFile(draft, file),
                file: file,
              ),
            for (final entry in draft.caseFiles.entries)
              attachmentCard(
                entry.value.name,
                locked
                    ? null
                    : () =>
                          updateMobile(() => draft.caseFiles.remove(entry.key)),
              ),
          ],
        ),
      );

  Widget attachmentCard(String name, VoidCallback? remove, {XFile? file}) {
    final c = context;
    final image = file != null && _isChatImage(name);
    final preview = image
        ? Image.file(
            File(file.path),
            width: 32,
            height: 32,
            cacheWidth: 144,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const GlyphIcon(_photoGlyph),
          )
        : const GlyphIcon(lawIcon, size: 20);
    return Surface(
      shape: AppShape.md,
      color: SurfaceLevel.block.colorOf(c.colorScheme),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: SizedBox.square(
              dimension: 32,
              child: image
                  ? PressRegion(
                      shape: AppShape.sm,
                      onTap: () => showPage(
                        c,
                        name,
                        InteractiveViewer(
                          child: Center(
                            child: Image.file(
                              File(file.path),
                              errorBuilder: (_, _, _) => const Text('无法预览此图片'),
                            ),
                          ),
                        ),
                      ),
                      child: ClipRSuperellipse(
                        borderRadius: AppRadius.sm,
                        child: preview,
                      ),
                    )
                  : Center(child: preview),
            ),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 145),
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: AppTextStyle.footnote.of(c),
            ),
          ),
          icon(Glyphs.close, '移除 $name', remove),
        ],
      ),
    );
  }
}

Future<Uint8List> _photoAsPng(XFile file) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(
      await file.readAsBytes(),
      targetWidth: 1800,
      allowUpscaling: false,
    );
    image = (await codec.getNextFrame()).image;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes != null) {
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    }
  } catch (_) {
    throw Failure('无法转换「${file.name}」，请改用 JPEG 或 PNG');
  } finally {
    image?.dispose();
    codec?.dispose();
  }
  throw Failure('无法转换「${file.name}」，请改用 JPEG 或 PNG');
}

class _AiCaseMaterials extends StatelessWidget {
  const _AiCaseMaterials(this.api, this.caseId, this.userId);
  final JurionaApi api;
  final String caseId, userId;

  @override
  Widget build(BuildContext context) => Remote(
    () => (
      api.get('/cases/$caseId'),
      api.items('/cases/$caseId/documents'),
      api.items('/ai/external-files'),
    ).wait,
    (c, data, _) {
      final (info, docs, external) = data;
      final owner = info['ownerId'] == userId;
      final rows = docs.where((doc) {
        final current = doc['latestVersion'];
        return current is Map &&
            current['scanStatus'] == 'passed' &&
            current['id'] is String &&
            (owner && doc['ownerId'] == userId ||
                external.any(
                  (file) => _isApproved(file, current['id'] as String),
                ));
      }).toList();
      return page([
        muted(c, '仅显示可外发的材料。发送前需要确认授权。'),
        gap,
        if (rows.isEmpty) muted(c, '没有可用材料，请确认扫描通过及案件权限。'),
        for (final doc in rows)
          tile(
            c,
            doc['title'],
            sub: doc['latestVersion']['filename'],
            glyph: lawIcon,
            tap: () {
              final version = doc['latestVersion'] as Json;
              final name = version['filename'] as String;
              final purpose =
                  RegExp(
                    r'\.(pdf|docx?|pptx?)$',
                    caseSensitive: false,
                  ).hasMatch(name)
                  ? 'text_recognition'
                  : 'user_data';
              Navigator.pop(c, (
                doc['id'] as String,
                _CaseAiFile(name, purpose, version['id']),
              ));
            },
          ),
      ]);
    },
  );
}
