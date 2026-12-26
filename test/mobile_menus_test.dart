import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _HistoryApi extends Stub {
  _HistoryApi({this.agent = false, this.multiple = false});
  final bool agent;
  final bool multiple;
  String get sessionPath => agent ? '/ai/sessions' : '/ai/chats';
  String? title = '合同咨询';
  final changes = <String>[];
  String? pinnedAt;
  String updatedAt = '2027-01-09T08:00:00Z';
  bool second = true;

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path == sessionPath) {
      return [
        if (title != null)
          {
            'id': 'c1',
            'title': title,
            'pinnedAt': pinnedAt,
            'updatedAt': updatedAt,
          },
        if (multiple && second)
          {'id': 'c2', 'title': '最近会话', 'updatedAt': '2027-01-10T08:00:00Z'},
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
    if (multiple && path == '$sessionPath/c2') {
      expect(method, 'DELETE');
      second = false;
      return null;
    }
    expect(path, '$sessionPath/c1');
    changes.add(method);
    if (data is Map && data.containsKey('pinned')) {
      pinnedAt = data['pinned'] == true ? '2027-01-11T08:00:00Z' : null;
      return {'pinnedAt': pinnedAt};
    }
    if (method == 'DELETE') {
      title = null;
      return null;
    }
    title = (data as Json)['title'];
    updatedAt = '2027-01-11T08:00:00Z';
    return {'title': title, 'updatedAt': updatedAt};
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
  testWidgets('历史会话重命名后采用服务器新时间并立即重新排序', (t) async {
    final api = _HistoryApi(multiple: true);
    await start(t, api: api);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('历史会话'));
    await t.pumpAndSettle();
    expect(
      t.getCenter(find.text('合同咨询')).dy,
      greaterThan(t.getCenter(find.text('最近会话')).dy),
    );
    await t.tap(find.byTooltip('管理 合同咨询'));
    await t.pumpAndSettle();
    await t.tap(item('重命名'));
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      ),
      '新标题',
    );
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(api.changes, ['PATCH']);
    expect(
      t.getCenter(find.text('新标题')).dy,
      lessThan(t.getCenter(find.text('最近会话')).dy),
    );
  });

  testWidgets('手机历史抽屉的外框在系统安全区内，上下均有留白', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    await start(t);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('历史会话'));
    await t.pumpAndSettle();

    final history = find.byType(ConversationHistory);
    final panel = find
        .ancestor(of: history, matching: find.byType(Surface))
        .first;
    final bounds = t.getRect(panel);
    expect(bounds.top, 44 + 12);
    expect(bounds.bottom, 812 - 34 - 12);
    expect(t.widget<Surface>(panel).clipBehavior, Clip.antiAlias);

    await t.tapAt(Offset(bounds.center.dx, bounds.top - 4));
    await t.pumpAndSettle();
    expect(history, findsNothing);
  });

  testWidgets('历史左侧抽屉可置顶，并多选删除会话', (t) async {
    final api = _HistoryApi(multiple: true);
    await start(t, api: api);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('历史会话'));
    await t.pumpAndSettle();
    final history = find.byType(ConversationHistory);
    expect(t.getTopLeft(history).dx, 0);
    expect(find.byType(SheetDragHandle), findsNothing);
    expect(
      t.getCenter(find.text('最近会话')).dy,
      lessThan(t.getCenter(find.text('合同咨询')).dy),
    );
    await t.tap(find.byTooltip('管理 合同咨询'));
    await t.pumpAndSettle();
    await t.tap(item('置顶'));
    await t.pumpAndSettle();
    expect(api.pinnedAt, isNotNull);
    expect(
      t.getCenter(find.text('合同咨询')).dy,
      lessThan(t.getCenter(find.text('最近会话')).dy),
    );
    await t.tap(find.byTooltip('管理 合同咨询'));
    await t.pumpAndSettle();
    expect(item('取消置顶'), findsOneWidget);
    await t.tap(item('多选'));
    await t.pumpAndSettle();
    await t.tap(find.text('最近会话'));
    await t.pumpAndSettle();
    expect(find.text('已选 2 条'), findsOneWidget);
    await t.tap(find.text('删除所选'));
    await t.pumpAndSettle();
    await t.tap(find.text('删除').last);
    await t.pumpAndSettle();
    expect(api.title, isNull);
    expect(api.second, isFalse);
    expect(find.text('还没有历史会话'), findsOneWidget);
  });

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
        await t.tap(find.bySemanticsLabel('切换到工作'));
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
