import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _MobileApi extends Stub {
  String? thinking;
  bool? requestedSearch;
  List<String> requestedFiles = [];
  int chatRequests = 0, uploads = 0;
  Json? run;
  final chunks = StreamController<String>();
  final chatStarted = Completer<void>();
  final attached = <Json>[];
  int modelRequests = 0;
  Future<Json>? firstModelResponse;

  @override
  Future<Json> get(String path, [Json? query]) async {
    if (path == '/ai/models') {
      if (++modelRequests == 1 && firstModelResponse != null) {
        return firstModelResponse!;
      }
      return {
        'defaultModel': 'deepseek-v4-pro',
        'items': [
          {'id': 'deepseek-flash', 'attachments': true},
        ],
      };
    }
    return super.get(path, query);
  }

  @override
  Future<dynamic> request(
    String method,
    String path, {
    Object? data,
    Json? query,
    ResponseType type = ResponseType.json,
    CancelToken? cancel,
    Json? headers,
    ProgressCallback? onSendProgress,
  }) async {
    expect((method, path), ('POST', '/ai/attachments'));
    final body = data as FormData;
    expect(Map.fromEntries(body.fields), {'confirmed': 'true'});
    expect(body.files.single.value.filename, 'contract.txt');
    uploads++;
    onSendProgress?.call(10, 10);
    return {
      'id': 'upload-1',
      'expiresAt': DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String(),
    };
  }

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path == '/cases/a/documents') {
      return [
        {
          'id': 'd1',
          'ownerId': 'u',
          'title': '合同材料',
          'latestVersion': {
            'id': 'v1',
            'filename': '合同.pdf',
            'scanStatus': 'passed',
          },
        },
      ];
    }
    return super.items(path, query);
  }

  @override
  Stream<String> chat(
    String id,
    String text,
    CancelToken cancel, {
    String? thinking,
    bool webSearch = false,
    List<String> attachmentIds = const [],
    void Function(String, Json)? onEvent,
  }) {
    this.thinking = thinking;
    chatRequests++;
    requestedSearch = webSearch;
    requestedFiles = attachmentIds;
    if (!chatStarted.isCompleted) chatStarted.complete();
    if (webSearch) {
      onEvent?.call('search.completed', {
        'answer': '请阅读相关规定 [1]',
        'sources': [
          {
            'number': 1,
            'title': '公开法规网站',
            'url': 'https://example.org/law',
            'snippet': '公开摘要',
          },
        ],
      });
      return Stream.value('请阅读相关规定');
    }
    return chunks.stream;
  }

  @override
  Future<dynamic> post(String path, Json body, {CancelToken? cancel}) async {
    if (path == '/ai/chats' || path == '/ai/sessions') return {'id': 'c1'};
    if (path == '/ai/documents/d1/external-file') {
      attached.add(body);
      return {'versionId': 'v1'};
    }
    expect(path, '/ai/sessions/c1/runs');
    run = body;
    return {'runId': 'r1'};
  }

  @override
  Stream<(String, Json, String)> events(
    String id,
    String last,
    CancelToken cancel,
  ) async* {
    yield ('reasoning.delta', {'text': '内部推理'}, '1');
    yield (
      'agent.event',
      {
        'response': {
          'choices': [
            {
              'message': {
                'tool_calls': [
                  {
                    'id': 'call-1',
                    'function': {'name': 'search_laws', 'arguments': '内部参数'},
                  },
                ],
              },
            },
          ],
        },
      },
      '2',
    );
    yield (
      'message.delta',
      {
        'choices': [
          {
            'delta': {'role': 'tool', 'tool_id': 'call-1', 'content': '内部工具结果'},
          },
        ],
      },
      '3',
    );
    yield ('run.completed', {'content': '已完成检索'}, '4');
  }
}

Future<_MobileApi> _start(WidgetTester t) async {
  await t.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final api = _MobileApi();
  await t.pumpWidget(JurionaApp(api: api, mobile: true));
  await t.pumpAndSettle();
  t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
  await t.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('工作模式点输入框后，键盘出现时保持输入焦点', (t) async {
    await _start(t);
    addTearDown(t.view.resetViewInsets);
    await t.tap(find.bySemanticsLabel('切换到工作'));
    await t.pumpAndSettle();
    final composer = find.byType(EditableText);
    await t.tap(composer);
    await t.pump();
    expect(t.testTextInput.isVisible, isTrue);
    final field = t.state<EditableTextState>(composer);

    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    expect(find.text('关联案件'), findsNothing);
    expect(t.state<EditableTextState>(composer), same(field));
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('工作草稿');
    await t.pump();
    expect(field.widget.controller.text, '工作草稿');

    t.view.viewInsets = const FakeViewPadding(bottom: 520);
    await t.pumpAndSettle();
    expect(t.state<EditableTextState>(composer), same(field));
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(t.testTextInput.isVisible, isTrue);

    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('关联案件'), findsOneWidget);
    expect(t.state<EditableTextState>(composer), same(field));
    expect(field.widget.controller.text, '工作草稿');
  });

  testWidgets('只有手机 AI 页隐藏底栏并可左右滑出，返回时保留草稿', (t) async {
    await _start(t);
    final dock = find.byType(NavigationDock);
    final welcome = find.text('你好，律师');
    expect(dock, findsNothing);
    await t.enterText(find.byType(EditableText).last, '保留这条草稿');

    await t.drag(welcome, const Offset(120, 0));
    await t.pumpAndSettle();
    expect(t.widget<NavigationDock>(dock).selectedIndex, 1);
    expect(find.byType(Cases), findsOneWidget);

    await t.drag(find.byType(Cases), const Offset(-120, 0));
    await t.pumpAndSettle();
    expect(t.widget<NavigationDock>(dock).selectedIndex, 1);

    t.widget<NavigationDock>(dock).onSelected(2);
    await t.pumpAndSettle();
    expect(dock, findsNothing);
    expect(find.text('保留这条草稿'), findsOneWidget);

    await t.drag(welcome, const Offset(0, -120));
    await t.pumpAndSettle();
    expect(welcome, findsOneWidget);
    expect(dock, findsNothing);

    await t.drag(welcome, const Offset(-120, 0));
    await t.pumpAndSettle();
    expect(t.widget<NavigationDock>(dock).selectedIndex, 3);
    expect(t.widget<Library>(find.byType(Library)).kind, 'laws');
  });

  testWidgets('移动 AI 输入卡片有景深，顶栏与其他页面共用操作组', (t) async {
    await _start(t);
    final actions = find.byType(TonalButtonGroup);
    final more = find.descendant(of: actions, matching: find.byTooltip('更多'));
    for (final label in ['新建', '搜索', '更多']) {
      expect(
        find.descendant(of: actions, matching: find.byTooltip(label)),
        findsOneWidget,
      );
    }
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '发消息…',
    );
    final composer = find
        .ancestor(
          of: field,
          matching: find.byWidgetPredicate(
            (w) => w is Surface && w.elevation > 0,
          ),
        )
        .first;
    expect(t.widget<Surface>(composer).elevation, greaterThan(0));
    final disclaimer = t.widget<Text>(find.text('本回答由AI生成，内容仅供参考，请仔细甄别'));
    expect(disclaimer.style?.fontSize, 11);
    final add = find.byTooltip('添加附件');
    expect(t.getCenter(add).dx, greaterThan(t.getCenter(find.text('智能搜索')).dx));
    expect(t.getCenter(add).dx, lessThan(t.getCenter(find.byTooltip('发送')).dx));

    await t.tap(more);
    await t.pumpAndSettle();
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('写入提案'), findsOneWidget);
    final light = t.widget<Surface>(composer).color;
    await t.tap(find.text('切换到深色'));
    await t.pumpAndSettle();
    expect(t.widget<Surface>(composer).color, isNot(light));
    expect(find.byTooltip('新建会话'), findsOneWidget);
    await t.tap(find.byTooltip('新建'));
    await t.pumpAndSettle();
    expect(find.text('新建会话'), findsNothing);
    expect(find.text('新建案件'), findsOneWidget);
  });

  testWidgets('移动普通对话发送深度思考参数，短消息限宽，回答逐步更新', (t) async {
    final api = await _start(t);
    expect(find.text('智能搜索'), findsOneWidget);
    expect(find.text('深度思考'), findsOneWidget);
    await t.tap(find.text('深度思考'));
    final attachment = find.ancestor(
      of: find.byTooltip('添加附件'),
      matching: find.byType(PopupAnchor),
    );
    final more = find.ancestor(
      of: find.byTooltip('更多'),
      matching: find.byType(PopupAnchor),
    );
    expect(
      t.widget<PopupAnchor>(attachment).placement,
      t.widget<PopupAnchor>(more).placement,
    );
    await t.tap(find.byTooltip('添加附件'));
    await t.pumpAndSettle();
    expect(find.byType(PopupMenu), findsOneWidget);
    expect(find.byType(SheetDragHandle), findsNothing);
    expect(find.text('拍照'), findsOneWidget);
    expect(find.text('从相册选择'), findsOneWidget);
    expect(find.text('选择文件'), findsOneWidget);
    await t.tapAt(const Offset(195, 140));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, '你好');
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    await t.pump();
    expect(api.thinking, 'high');
    final bubble = find.ancestor(
      of: find.text('你好'),
      matching: find.byType(ContextMenuRegion),
    );
    expect(t.getSize(bubble).width, lessThan(120));
    expect(find.byTooltip('停止生成'), findsOneWidget);
    api.chunks.add('## 分析\n\n第一段');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('分析', findRichText: true), findsOneWidget);
    expect(find.text('第一段', findRichText: true), findsOneWidget);
    api.chunks.add(List.generate(45, (i) => '\n\n段落 $i：详细分析与说明。').join());
    await t.pump();
    await t.pump();
    final transcript = find.ancestor(
      of: find.text('你好'),
      matching: find.byType(ListView),
    );
    final scrollable = find
        .descendant(of: transcript, matching: find.byType(Scrollable))
        .first;
    final position = t.state<ScrollableState>(scrollable).position;
    await t.drag(transcript, const Offset(0, 220));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('回到最新'), findsOneWidget);
    final readingOffset = position.pixels;
    api.chunks.add('\n\n第二段');
    unawaited(api.chunks.close());
    await t.pumpAndSettle();
    expect(position.pixels, closeTo(readingOffset, 1));
    await t.tap(find.byTooltip('回到最新'));
    await t.pumpAndSettle();
    expect(position.extentAfter, lessThan(2));
    expect(find.text('第二段', findRichText: true), findsOneWidget);
    expect(find.byTooltip('复制回答'), findsOneWidget);
  });

  testWidgets('移动 Agent 有独立的强度选项，流式过程默认折叠', (t) async {
    final api = await _start(t);
    expect(find.text('对话'), findsOneWidget);
    expect(find.text('工作'), findsNothing);
    await t.tap(find.bySemanticsLabel('切换到工作'));
    await t.pumpAndSettle();
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('工作'), findsOneWidget);
    expect(find.text('对话'), findsNothing);
    expect(find.text('智能搜索'), findsNothing);
    expect(find.text('深度思考'), findsNothing);
    await t.tap(find.text('模型'));
    await t.pumpAndSettle();
    expect(find.byType(PopupMenu), findsOneWidget);
    expect(find.byType(SheetDragHandle), findsNothing);
    await t.tap(find.text('deepseek-flash'));
    await t.pumpAndSettle();
    await t.tap(find.text('强度：默认'));
    await t.pumpAndSettle();
    await t.tap(find.text('最高'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, '检索法规');
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    await t.pumpAndSettle();
    expect(api.run, containsPair('thinking', 'max'));
    expect(api.run, containsPair('model', 'deepseek-flash'));
    expect(api.run, containsPair('externalScope', 'none'));
    expect(find.text('已完成检索', findRichText: true), findsOneWidget);
    expect(find.textContaining('• 检索法规'), findsNothing);
    await t.tap(find.textContaining('已调用 1 次工具'));
    await t.pumpAndSettle();
    expect(find.text('• 检索法规 · 已返回'), findsOneWidget);
    expect(find.textContaining('内部推理'), findsNothing);
    expect(find.textContaining('内部参数'), findsNothing);
    expect(find.textContaining('内部工具结果'), findsNothing);
  });

  testWidgets('工作模式的模型菜单打开后显示加载状态，失败时可在原菜单重试', (t) async {
    final api = await _start(t);
    final response = Completer<Json>();
    api.firstModelResponse = response.future;
    await t.tap(find.bySemanticsLabel('切换到工作'));
    await t.pumpAndSettle();
    await t.tap(find.text('模型'));
    await t.pumpAndSettle();
    expect(find.text('正在加载模型…'), findsOneWidget);
    expect(find.byType(PopupMenu), findsOneWidget);
    response.completeError(const Failure('测试网络不可用'));
    await t.pumpAndSettle();
    expect(find.text('无法加载模型'), findsOneWidget);
    expect(find.text('测试网络不可用'), findsOneWidget);
    await t.tap(find.text('重试'));
    await t.pumpAndSettle();
    expect(api.modelRequests, 2);
    expect(find.text('账号默认'), findsOneWidget);
    await t.tap(find.text('deepseek-flash'));
    await t.pumpAndSettle();
    expect(find.text('模型：Flash'), findsOneWidget);
    expect(find.byType(PopupMenu), findsNothing);
  });

  testWidgets('智能搜索随消息启用模型联网并展示来源', (t) async {
    final api = await _start(t);
    await t.tap(find.text('智能搜索'));
    await t.enterText(find.byType(EditableText).last, '私人案情正文');
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    await t.pumpAndSettle();
    expect(api.chatRequests, 1);
    expect(api.requestedSearch, isTrue);
    expect(find.byType(Editor), findsNothing);
    expect(find.text('请阅读相关规定 [1]', findRichText: true), findsOneWidget);
    expect(find.text('[1] 公开法规网站'), findsOneWidget);
    await t.tap(find.text('[1] 公开法规网站'));
    await t.pumpAndSettle();
    expect(find.text('公开摘要'), findsOneWidget);
  });

  testWidgets('本地文件经过授权才上传并将临时编号发给聊天', (t) async {
    final api = await _start(t);
    final dir = Directory.systemTemp.createTempSync('ai-attachment-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/contract.txt')..writeAsStringSync('合同正文');
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => [file.path],
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await t.tap(find.byTooltip('添加附件'));
    await t.pumpAndSettle();
    await t.tap(find.text('选择文件'));
    await t.pumpAndSettle();
    expect(find.text('contract.txt'), findsOneWidget);
    expect(api.uploads, 0);
    await t.enterText(find.byType(EditableText).last, '读取文件');
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    await t.pumpAndSettle();
    expect(api.chatRequests, 0);
    expect(api.uploads, 0);
    await t.tap(find.text('授权并发送'));
    // Release both the dialog and real file IO, whose futures complete outside fake time.
    for (
      var attempt = 0;
      attempt < 20 && !api.chatStarted.isCompleted;
      attempt++
    ) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
    }
    await t.pump();
    expect(api.uploads, 1);
    expect(api.requestedFiles, ['upload-1']);
    api.chunks.add('已读取');
    unawaited(api.chunks.close());
    await t.pumpAndSettle();
    expect(find.text('已读取', findRichText: true), findsOneWidget);
    expect(find.byTooltip('移除 contract.txt'), findsNothing);
  });

  testWidgets('Agent 关联已有材料，确认前不外发，确认后提交获准的文档 ID', (t) async {
    final api = await _start(t);
    await t.tap(find.bySemanticsLabel('切换到工作'));
    await t.pumpAndSettle();
    await t.tap(find.text('关联案件'));
    await t.pumpAndSettle();
    await t.tap(find.text('合同争议'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('添加附件'));
    await t.pumpAndSettle();
    await t.tap(find.text('从案件材料中选择'));
    await t.pumpAndSettle();
    await t.tap(find.text('合同材料'));
    await t.pumpAndSettle();
    expect(find.text('合同.pdf'), findsOneWidget);
    expect(api.attached, isEmpty);
    await t.enterText(find.byType(EditableText).last, '核对合同');
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    await t.pumpAndSettle();
    expect(api.attached, isEmpty);
    expect(api.run, isNull);
    await t.tap(find.text('授权并发送'));
    await t.pumpAndSettle();
    expect(api.attached, [
      {'confirmed': true, 'purpose': 'text_recognition'},
    ]);
    expect(api.run, containsPair('externalScope', 'approved_documents'));
    expect(api.run, containsPair('documentsConfirmed', true));
    expect(api.run, containsPair('documentIds', ['d1']));
    expect(find.text('已完成检索', findRichText: true), findsOneWidget);
  });
}
