import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _MobileApi extends Stub {
  String? thinking;
  Json? run;
  final chunks = StreamController<String>();
  final attached = <Json>[];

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
    void Function(String, Json)? onEvent,
  }) {
    this.thinking = thinking;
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
  testWidgets('移动普通对话发送深度思考参数，短消息限宽，回答逐步更新', (t) async {
    final api = await _start(t);
    expect(find.text('智能搜索'), findsOneWidget);
    expect(find.text('深度思考'), findsOneWidget);
    await t.tap(find.text('深度思考'));
    await t.tap(find.byTooltip('添加附件'));
    await t.pumpAndSettle();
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
    t
        .widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>))
        .onChanged(true);
    await t.pumpAndSettle();
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('智能搜索'), findsNothing);
    expect(find.text('深度思考'), findsNothing);
    await t.tap(find.text('强度：默认'));
    await t.pumpAndSettle();
    await t.tap(find.text('最高'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, '检索法规');
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    await t.pumpAndSettle();
    expect(api.run, containsPair('thinking', 'max'));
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

  testWidgets('Agent 关联已有材料，确认前不外发，确认后提交获准的文档 ID', (t) async {
    final api = await _start(t);
    t
        .widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>))
        .onChanged(true);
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
