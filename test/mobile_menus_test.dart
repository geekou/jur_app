import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _HistoryApi extends Stub {
  _HistoryApi({this.agent = false});
  final bool agent;
  String get sessionPath => agent ? '/ai/sessions' : '/ai/chats';
  String? title = '合同咨询';
  final changes = <String>[];

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path == sessionPath) {
      return [
        if (title != null) {'id': 'c1', 'title': title},
      ];
    }
    return super.items(path, query);
  }

  @override
  Future<Json> get(String path, [Json? query]) async {
    if (path == '$sessionPath/c1/messages') {
      expect(
        query,
        agent ? {'offset': 0, 'limit': 50} : {'after': 0, 'limit': 50},
      );
      return {
        'items': [
          {'question': '问题一', 'answer': '答复一'},
        ],
        'hasMore': false,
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
    expect(path, '$sessionPath/c1');
    changes.add(method);
    title = method == 'DELETE' ? null : (data as Json)['title'];
    return <String, dynamic>{};
  }
}

Future<void> start(WidgetTester t, {bool mobile = true, Stub? api}) async {
  await t.binding.setSurfaceSize(
    mobile ? const Size(375, 812) : const Size(1200, 820),
  );
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(JurionaApp(api: api ?? _HistoryApi(), mobile: mobile));
  await t.pumpAndSettle();
}

Future<void> openMenu(WidgetTester t) async {
  final button = find.byTooltip('展开菜单');
  final anchor = find.ancestor(of: button, matching: find.byType(PopupAnchor));
  expect(
    t.widget<PopupAnchor>(anchor).placement,
    PopupPlacement.overAnchorStart,
  );
  await t.tap(button);
  await t.pumpAndSettle();
  expect(find.byType(PopupMenu), findsOneWidget);
  expect(find.byTooltip('收起菜单'), findsNothing);
}

Finder item(String name) =>
    find.descendant(of: find.byType(PopupMenu), matching: find.text(name));

void main() {
  testWidgets('手机案件与法规弹窗保留选择，点外部关闭', (t) async {
    await start(t);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    await openMenu(t);
    for (final title in caseTabs) {
      expect(item(title), findsOneWidget);
    }
    await t.tap(item('客户管理'));
    await t.pumpAndSettle();
    expect(find.byType(Clients), findsOneWidget);
    await openMenu(t);
    expect(
      t.widget<PopupMenu>(find.byType(PopupMenu)).items[1].checked,
      isTrue,
    );
    await t.tapAt(const Offset(335, 600));
    await t.pumpAndSettle();
    expect(find.byType(PopupMenu), findsNothing);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(3);
    await t.pumpAndSettle();
    await openMenu(t);
    await t.tap(item('法律资讯'));
    await t.pumpAndSettle();
    expect(t.widget<Library>(find.byType(Library)).kind, 'news');
    await openMenu(t);
    expect(
      t.widget<PopupMenu>(find.byType(PopupMenu)).items.last.checked,
      isTrue,
    );
    await t.tap(item('法规导航'));
    await t.pumpAndSettle();
    expect(t.widget<Library>(find.byType(Library)).kind, 'laws');
  });

  for (final agent in [false, true]) {
    testWidgets('手机 ${agent ? 'Agent' : 'AI 对话'} 历史面板重命名和删除，恢复独立草稿', (t) async {
      final api = _HistoryApi(agent: agent);
      await start(t, api: api);
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      if (agent) {
        t
            .widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>))
            .onChanged(true);
        await t.pumpAndSettle();
      }
      await t.enterText(find.byType(EditableText).last, '保留的草稿');
      await t.tap(find.byTooltip('历史会话'));
      await t.pumpAndSettle();
      await t.tap(find.text('合同咨询'));
      await t.pumpAndSettle();
      expect(find.byType(PopupMenu), findsNothing);
      expect(find.text('答复一'), findsOneWidget);
      await t.tap(find.byTooltip('历史会话'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('管理 合同咨询'));
      await t.pumpAndSettle();
      await t.tap(item('重命名'));
      await t.pumpAndSettle();
      final alert = find.byType(AlertDialog);
      await t.enterText(
        find.descendant(of: alert, matching: find.byType(EditableText)),
        '新标题',
      );
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(api.changes, ['PATCH']);
      await t.tap(find.byTooltip('管理 新标题'));
      await t.pumpAndSettle();
      await t.tap(item('删除'));
      await t.pumpAndSettle();
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(api.changes, ['PATCH']);
      await t.tap(find.byTooltip('管理 新标题'));
      await t.pumpAndSettle();
      await t.tap(item('删除'));
      await t.pumpAndSettle();
      await t.tap(find.text('删除').last);
      await t.pumpAndSettle();
      expect(api.changes, ['PATCH', 'DELETE']);
      expect(find.text('还没有历史会话'), findsOneWidget);
      await t.tap(find.byTooltip('关闭历史会话'));
      await t.pumpAndSettle();
      expect(find.text('保留的草稿'), findsOneWidget);
    });
  }

  testWidgets('桌面 AI 保持会话抽屉和导航侧栏', (t) async {
    await start(t, mobile: false);
    t.widget<NavigationSidebar>(find.byType(NavigationSidebar)).onSelected(6);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('展开菜单'));
    await t.pumpAndSettle();
    expect(find.byType(PopupMenu), findsNothing);
    expect(find.byTooltip('收起菜单'), findsOneWidget);
    await t.tap(find.text('合同咨询'));
    await t.pumpAndSettle();
    expect(find.text('答复一'), findsOneWidget);
    expect(find.byType(NavigationSidebar), findsOneWidget);
  });
}
