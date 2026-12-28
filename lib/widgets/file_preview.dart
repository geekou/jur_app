part of '../application.dart';

enum _PreviewKind { image, text, pdf, docx, video, audio }

_PreviewKind? _previewKind(String name, String mime) {
  final ext = name.split('.').last.toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'bmp' => _PreviewKind.image,
    'txt' ||
    'md' ||
    'csv' ||
    'json' ||
    'log' ||
    'xml' ||
    'srt' => _PreviewKind.text,
    'pdf' => _PreviewKind.pdf,
    'docx' => _PreviewKind.docx,
    'mp4' ||
    'mov' ||
    'mkv' ||
    'webm' ||
    'avi' ||
    'm4v' ||
    'mpeg' ||
    'mpg' ||
    '3gp' => _PreviewKind.video,
    'mp3' ||
    'wav' ||
    'ogg' ||
    'oga' ||
    'opus' ||
    'flac' ||
    'm4a' ||
    'aac' ||
    'wma' => _PreviewKind.audio,
    _ when mime.startsWith('audio/') => _PreviewKind.audio,
    _ when mime.startsWith('video/') => _PreviewKind.video,
    _ when mime == 'application/pdf' => _PreviewKind.pdf,
    _ when mime.startsWith('text/') => _PreviewKind.text,
    _ => null,
  };
}

class _FilePreview extends StatefulWidget {
  const _FilePreview(
    this.api,
    this.path,
    this.name, {
    this.mime = '',
    this.inline = false,
  });
  final JurionaApi api;
  final String path, name, mime;
  final bool inline;
  @override
  State<_FilePreview> createState() => _FilePreviewState();
}

class _FilePreviewState extends State<_FilePreview>
    with AutomaticKeepAliveClientMixin {
  final cancel = CancelToken();
  late final kind = _previewKind(widget.name, widget.mime);
  late Future<void> ready = load();
  Directory? temp;
  File? file;
  String? text;
  late final pdfController = pdf.PdfViewerController();
  @override
  bool get wantKeepAlive => widget.inline;

  Widget layout(BuildContext c, List<Widget> children) => widget.inline
      ? panel(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        )
      : page(children);

  @override
  void dispose() {
    cancel.cancel();
    final current = temp;
    if (current != null) unawaited(_removePreview(current));
    super.dispose();
  }

  Future<void> load() async {
    final format = kind;
    if (format == null) throw const Failure('该文件格式不支持在 App 内预览');
    final limit = switch (format) {
      _PreviewKind.text => 4 * 1024 * 1024,
      _PreviewKind.image => 12 * 1024 * 1024,
      _PreviewKind.docx || _PreviewKind.pdf => 64 * 1024 * 1024,
      _ => 256 * 1024 * 1024,
    };
    final dir = await (await getTemporaryDirectory()).createTemp(
      'juriona-preview-',
    );
    try {
      final ext =
          RegExp(r'\.[a-zA-Z0-9]{1,12}$').firstMatch(widget.name)?[0] ?? '';
      final destination = File('${dir.path}/preview$ext');
      if (!mounted) {
        await _removePreview(dir);
        return;
      }
      final response = await widget.api.request(
        'GET',
        widget.path,
        type: ResponseType.stream,
        cancel: cancel,
      ) as ResponseBody;
      var length = 0;
      final sink = destination.openWrite();
      try {
        await sink.addStream(
          response.stream.map((chunk) {
            length += chunk.length;
            if (length > limit) {
              throw Failure('预览文件超过 ${limit ~/ (1024 * 1024)} MiB，请下载后查看');
            }
            return chunk;
          }),
        );
      } finally {
        await sink.close();
      }
      if (length == 0) throw const Failure('文件内容为空');
      if (format == _PreviewKind.text) {
        text = utf8.decode(
          await destination.readAsBytes(),
          allowMalformed: true,
        );
      } else if (format == _PreviewKind.docx) {
        text = await compute(_docxText, destination.path);
      }
      if (!mounted) {
        await _removePreview(dir);
        return;
      }
      temp = dir;
      file = destination;
    } catch (_) {
      await _removePreview(dir);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext c) {
    super.build(c);
    return FutureBuilder<void>(
      future: ready,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return widget.inline
              ? layout(c, [
                  muted(c, '正在加载法规原版…'),
                  gap,
                  const LinearProgressIndicator(),
                ])
              : const Center(child: ActivityIndicator());
        }
        if (snapshot.hasError) {
          return layout(c, [
            heading(c, '无法预览'),
            muted(c, explain(snapshot.error!)),
            gap,
            TonalButton(
              label: '重试',
              onPressed: () => setState(() => ready = load()),
            ),
            if (!widget.inline)
              CommitButton(
                '下载到本机',
                () => _saveRemoteFile(
                  c,
                  widget.api,
                  widget.path,
                  widget.name,
                  widget.mime.isEmpty
                      ? 'application/octet-stream'
                      : widget.mime,
                ),
              ),
          ]);
        }
        return switch (kind!) {
          _PreviewKind.text || _PreviewKind.docx => layout(c, [
            if (kind == _PreviewKind.docx) ...[
              muted(c, 'DOCX 正文预览 · 完整排版请下载原文件查看'),
              gap,
            ],
            SelectableText(text ?? ''),
          ]),
          _PreviewKind.image => InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: Image.file(
                file!,
                cacheWidth: 2200,
                errorBuilder: (_, _, _) => const Text('无法解码图片'),
              ),
            ),
          ),
          _PreviewKind.pdf => pdfPreview(c),
          _PreviewKind.video || _PreviewKind.audio => _MediaPreview(
            file!,
            video: kind == _PreviewKind.video,
          ),
        };
      },
    );
  }

  Widget pdfPreview(BuildContext c) {
    Widget viewer(pdf.PdfViewerController? controller) => material.Material(
      child: pdf.PdfViewer.file(
        file!.path,
        controller: controller,
        params: pdf.PdfViewerParams(
          errorBannerBuilder: (_, _, _, _) =>
              const Center(child: Text('无法打开 PDF，文件可能已加密或损坏')),
        ),
      ),
    );
    if (!widget.inline) return viewer(pdfController);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(
          c,
          '法规原版 · PDF',
          TonalButton(
            label: '全屏阅读',
            onPressed: () => showPage(c, '法规原版', viewer(null)),
          ),
        ),
        SizedBox(
          height: (MediaQuery.sizeOf(c).height * .7).clamp(300.0, 760.0),
          child: viewer(pdfController),
        ),
      ],
    );
  }
}

Future<void> _removePreview(Directory dir) async {
  try {
    await dir.delete(recursive: true);
  } on FileSystemException {
    // A platform viewer may briefly hold the file open while closing.
  }
}

String _docxText(String path) {
  try {
    final document = zip.ZipDecoder()
        .decodeBytes(File(path).readAsBytesSync())
        .find('word/document.xml');
    if (document == null || document.size > 8 * 1024 * 1024) {
      throw const FormatException();
    }
    final nodes = xml.XmlDocument.parse(utf8.decode(document.content));
    const word = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
    final text = nodes
        .findAllElements('p', namespace: word)
        .map((paragraph) {
          final line = StringBuffer();
          for (final node
              in paragraph.descendants.whereType<xml.XmlElement>()) {
            if (node.namespaceUri != word) continue;
            switch (node.localName) {
              case 't':
                line.write(node.innerText);
              case 'tab':
                line.write('\t');
              case 'br':
                line.writeln();
            }
          }
          return line.toString();
        })
        .join('\n');
    return text.trim().isEmpty ? '此文档没有可提取的正文。' : text;
  } on Exception {
    throw const Failure('无法读取 DOCX 正文，请检查文件或下载后查看');
  }
}

class _MediaPreview extends StatefulWidget {
  const _MediaPreview(this.file, {required this.video});
  final File file;
  final bool video;
  @override
  State<_MediaPreview> createState() => _MediaPreviewState();
}

class _MediaPreviewState extends State<_MediaPreview>
    with WidgetsBindingObserver {
  media.Player? player;
  media_video.VideoController? controller;
  StreamSubscription<String>? errors;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      media.MediaKit.ensureInitialized();
      final engine = media.Player(
        configuration: const media.PlayerConfiguration(
          protocolWhitelist: ['file'],
        ),
      );
      player = engine;
      if (widget.video) controller = media_video.VideoController(engine);
      errors = engine.stream.error.listen((_) => failed());
      unawaited(open(engine));
    } catch (_) {
      error = '当前设备无法初始化播放器';
    }
  }

  Future<void> open(media.Player engine) async {
    try {
      await engine.open(media.Media(widget.file.uri.toString()), play: false);
    } catch (_) {
      failed();
    }
  }

  void failed() {
    if (mounted) setState(() => error = '无法播放该文件，格式可能不受当前设备支持');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(player?.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(errors?.cancel());
    unawaited(player?.dispose());
    super.dispose();
  }

  String clock(Duration position) {
    final seconds = position.inSeconds;
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return '${seconds ~/ 60}:$remainder';
  }

  @override
  Widget build(BuildContext c) {
    final engine = player;
    if (engine == null || error != null) {
      return Center(child: Text(error ?? '播放器不可用'));
    }
    return Column(
      children: [
        if (controller case final video?)
          Expanded(
            child: media_video.Video(
              controller: video,
              controls: media_video.NoVideoControls,
            ),
          )
        else
          Expanded(
            child: Center(
              child: GlyphIcon(
                _soundFileGlyph,
                size: 64,
                color: c.colorScheme.primary,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: StreamBuilder<Duration>(
            stream: engine.stream.duration,
            initialData: engine.state.duration,
            builder: (_, total) {
              final duration = total.data ?? Duration.zero;
              return StreamBuilder<Duration>(
                stream: engine.stream.position,
                initialData: engine.state.position,
                builder: (_, current) {
                  final position = current.data ?? Duration.zero;
                  final end = duration.inMilliseconds.toDouble();
                  return Column(
                    children: [
                      Slider(
                        value: position.inMilliseconds.toDouble().clamp(0, end),
                        max: math.max(end, 1),
                        onChanged: end <= 0
                            ? null
                            : (value) => unawaited(
                                engine.seek(
                                  Duration(milliseconds: value.round()),
                                ),
                              ),
                      ),
                      Text('${clock(position)} / ${clock(duration)}'),
                      gap,
                      StreamBuilder<bool>(
                        stream: engine.stream.playing,
                        initialData: engine.state.playing,
                        builder: (_, playing) => FilledButton(
                          onPressed: () => guard(c, engine.playOrPause),
                          child: Text(playing.data == true ? '暂停' : '播放'),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

const _soundFileGlyph = Glyph([
  GlyphPath(
    'M2 12H4 M7 7V17 M12 3V21 M17 7V17 M20 12H22',
    role: GlyphRole.line,
  ),
]);
