import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _HistoryApi extends Stub {
  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path == '/ai/chats') {
      return [
        {'id': 'c1', 'title': '合同咨询'},
      ];
    }
    return super.items(path, query);
  }

  @override
  Future<Json> get(String path, [Json? query]) async {
    if (path == '/ai/chats/c1/messages') {
      return {
        'items': [
          {'question': '问题一', 'answer': '答复一'},
        ],
        'hasMore': false,
      };
    }
    return super.get(path, query);
  }
}

Future<void> start(WidgetTester t, {bool mobile = true}) async {
  await t.binding.setSurfaceSize(
    mobile ? const Size(375, 812) : const Size(1200, 820),
  );
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(JurionaApp(api: _HistoryApi(), mobile: mobile));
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

  testWidgets('手机 AI 弹窗切换历史、管理和恢复草稿', (t) async {
    await start(t);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, '保留的草稿');
    await openMenu(t);
    await t.tap(item('合同咨询'));
    await t.pumpAndSettle();
    expect(find.byType(PopupMenu), findsNothing);
    expect(find.text('答复一'), findsOneWidget);
    await openMenu(t);
    await t.tap(item('管理对话'));
    await t.pumpAndSettle();
    await t.tap(item('合同咨询'));
    await t.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    await t.tap(item('完成管理'));
    await t.pumpAndSettle();
    await t.tap(item('新建会话'));
    await t.pumpAndSettle();
    expect(find.text('保留的草稿'), findsOneWidget);
  });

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
