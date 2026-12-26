import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

Future<void> start(WidgetTester t, Stub api) async {
  await t.binding.setSurfaceSize(const Size(480, 960));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(JurionaApp(api: api, mobile: true));
  await t.pumpAndSettle();
}

class _SearchApi extends Stub {
  final queries = <String>[];
  final first = Completer<List<Json>>();

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path != '/search') return super.items(path, query);
    final q = query!['q'] as String;
    queries.add(q);
    if (queries.length == 1) return first.future;
    return [
      {'headline': '匹配$q', 'resourceType': 'case'},
    ];
  }
}

class _PlanApi extends Stub {
  final task = <String, dynamic>{
    'id': 't1',
    'title': '提交证据',
    'status': 'pending',
    'dueAt': '2027-01-10T08:00:00Z',
  };
  Json? submitted;

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path == '/tasks') {
      return [
        {...task},
      ];
    }
    return super.items(path, query);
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
    submitted = data as Json;
    if (path == '/tasks/t1' && method == 'PATCH') task.addAll(submitted!);
    return <String, dynamic>{};
  }
}

class _AgentApi extends Stub {
  _AgentApi(this.interrupted);
  final bool interrupted;
  final cursors = <String>[];
  int statusReads = 0;

  @override
  Future<dynamic> post(String path, Json body, {CancelToken? cancel}) async =>
      path == '/ai/sessions' ? {'id': 's1'} : {'runId': 'r1'};

  @override
  Stream<(String, Json, String)> events(
    String id,
    String last,
    CancelToken cancel,
  ) async* {
    cursors.add(last);
    if (interrupted && last.isEmpty) {
      yield ('message.delta', {'text': '部分结果'}, '1');
      return;
    }
    yield ('run.completed', {'content': '完整结果'}, '2');
  }

  @override
  Future<Json> get(String path, [Json? query]) async {
    if (path != '/ai/runs/r1') return super.get(path, query);
    statusReads++;
    if (interrupted && statusReads == 1) return {'status': 'running'};
    throw const Failure('任务状态查询失败');
  }
}

void main() {
  testWidgets('全局搜索按新词重新请求，忽略晚返回的旧结果，清空后可重搜', (t) async {
    final api = _SearchApi();
    await start(t, api);
    await t.tap(find.byTooltip('搜索'));
    await t.pumpAndSettle();
    Future<void> search(String text) async {
      await t.enterText(find.byType(EditableText).last, text);
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
    }

    await search('合同');
    await search('合同纠纷');
    api.first.complete([
      {'headline': '旧结果', 'resourceType': 'case'},
    ]);
    await t.pumpAndSettle();
    expect(find.text('旧结果'), findsNothing);
    expect(find.text('匹配合同纠纷'), findsOneWidget);
    await search('');
    expect(find.text('输入关键词搜索案件和客户'), findsOneWidget);
    await search('合同');
    await t.pumpAndSettle();
    expect(find.text('匹配合同'), findsOneWidget);
    expect(api.queries, ['合同', '合同纠纷', '合同']);
  });

  testWidgets('首页保存待办后刷新标题，清空截止时间传 null', (t) async {
    final api = _PlanApi();
    await start(t, api);
    await t.tap(find.text('提交证据'));
    await t.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Editor),
      matching: find.byType(EditableText),
    );
    await t.enterText(fields.first, '补充证据');
    await t.enterText(fields.at(1), '');
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(api.submitted, containsPair('dueAt', null));
    expect(find.text('补充证据'), findsOneWidget);
    expect(find.text('提交证据'), findsNothing);
  });

  testWidgets('清空日程结束时间时保留开始时间，新建待办未填日期时省略字段', (t) async {
    final api = _PlanApi();
    await start(t, api);
    final home = t.element(find.byType(Home));
    final event = planForm(
      home,
      api,
      true,
      x: {
        'id': 'e1',
        'title': '开庭',
        'startsAt': '2027-01-10T08:00:00Z',
        'endsAt': '2027-01-10T10:00:00Z',
      },
    );
    await t.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Editor),
      matching: find.byType(EditableText),
    );
    await t.enterText(fields.at(2), '');
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(await event, isTrue);
    expect(api.submitted, containsPair('endsAt', null));
    expect(api.submitted!['startsAt'], '2027-01-10T08:00:00.000Z');

    final task = planForm(home, api, false);
    await t.pumpAndSettle();
    await t.enterText(fields.first, '整理材料');
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(await task, isTrue);
    expect(api.submitted!.containsKey('dueAt'), isFalse);
  });

  testWidgets('办理事项按原始年月日回填，清空已有截止日期传 null', (t) async {
    await start(t, Stub());
    final home = t.element(find.byType(Home));
    Json? submitted;
    for (final clear in [false, true]) {
      final saved = edit(
        home,
        '编辑记录',
        const [Field('dueDate', '截止日期', date: true)],
        (body) async {
          submitted = body;
        },
        initial: {'dueDate': '2027-02-01T00:00:00Z'},
      );
      await t.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(Editor),
        matching: find.byType(EditableText),
      );
      expect(t.widget<EditableText>(field).controller.text, '2027-02-01');
      if (clear) await t.enterText(field, '');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(await saved, isTrue);
      expect(submitted, containsPair('dueDate', clear ? null : '2027-02-01'));
    }
  });

  for (final interrupted in [false, true]) {
    testWidgets('Agent ${interrupted ? '断流后续接' : '正常完成'}，收到完成事件后保留答案且不再查状态', (
      t,
    ) async {
      final api = _AgentApi(interrupted);
      await start(t, api);
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      t
          .widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>))
          .onChanged(true);
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText).last, '分析案情');
      await t.pump();
      await t.tap(find.byTooltip('发送'));
      await t.pumpAndSettle();
      expect(find.text('完整结果', findRichText: true), findsOneWidget);
      expect(api.statusReads, interrupted ? 1 : 0);
      expect(api.cursors, ['', if (interrupted) '1']);
      expect(
        t.widget<EditableText>(find.byType(EditableText).last).controller.text,
        isEmpty,
      );
    });
  }
}
