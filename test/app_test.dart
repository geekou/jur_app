import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:flutter/widgets.dart';

class Stub extends JurionaApi {
  Stub({this.signed = true});
  final bool signed;
  @override
  Future<Json?> restore() async => signed
      ? {'id': 'u', 'displayName': '律师', 'email': 'test@example.org'}
      : null;
  @override
  Future<Json> get(String path, [Json? query]) async => {
    'id': 'a',
    'ownerId': 'u',
    'title': '合同争议',
    'stage': 'trial',
    'activeCases': 1,
    'pendingEvents': 0,
    'pendingTasks': 0,
  };
  @override
  Future<List<Json>> items(String path, [Json? query]) async =>
      path == '/cases' ? [await get(path)] : [];
}

void main() {
  testWidgets('手机切换模式、选择案件和打开会话弹窗', (t) async {
    await t.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, '普通问题');
    await t.tap(find.bySemanticsLabel('切换到工作'));
    await t.pumpAndSettle();
    expect(find.text('普通问题'), findsNothing);
    await t.tap(find.text('关联案件'));
    await t.pumpAndSettle();
    await t.tap(find.text('合同争议'));
    await t.pumpAndSettle();
    expect(find.text('合同争议'), findsOneWidget);
    await t.tap(find.byTooltip('历史会话'));
    await t.pumpAndSettle();
    expect(find.byType(ConversationHistory), findsOneWidget);
    expect(find.text('Agent 会话'), findsOneWidget);
    await t.tap(find.text('新建会话').last);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('切换到对话'));
    await t.pumpAndSettle();
    expect(find.text('普通问题'), findsOneWidget);
  });

  test('地址与反向代理', () {
    expect(normalize('example.org/law/'), 'https://example.org/law/api/v1');
    expect(
      normalize('http://localhost:9852/api/v1/'),
      'http://localhost:9852/api/v1',
    );
    expect(() => normalize('https://test@host'), throwsA(isA<Failure>()));
  });
  test('跨字节事件', () async {
    final bytes = utf8.encode(
      'id: 3\nevent: run.completed\ndata: {"content":"法律"}\n\n',
    );
    final e = await parseEvents(Stream.fromIterable(bytes.map((v) => [v])))
        .single;
    expect(e.$2['content'], '法律');
    expect(e.$3, '3');
  });
  testWidgets('登录与邀请注册', (t) async {
    await t.pumpWidget(JurionaApp(api: Stub(signed: false), mobile: true));
    await t.pumpAndSettle();
    expect(find.text('后端地址'), findsWidgets);
    await t.ensureVisible(find.text('使用邀请码注册'));
    await t.tap(find.text('使用邀请码注册'));
    await t.pumpAndSettle();
    expect(find.text('邀请码'), findsWidgets);
  });
  testWidgets('首页日程入口打开日程标签', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();
    await t.tap(find.text('全部').first);
    await t.pumpAndSettle();
    expect(find.byType(Planner), findsOneWidget);
    expect(
      t
          .widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>))
          .value,
      isTrue,
    );
  });
  testWidgets('编辑表单提交时不会触发 Prism 按钮断言', (t) async {
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();
    final saved = Completer<void>();
    final result = edit(
      t.element(find.byType(Home)),
      '测试表单',
      const [],
      (_) => saved.future,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('保存'));
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
    saved.complete();
    await result;
    await t.pumpAndSettle();
  });
  testWidgets('全局快捷操作、站内搜索和深浅色切换', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();
    for (final tooltip in ['新建', '搜索', '更多']) {
      expect(find.byTooltip(tooltip), findsOneWidget);
    }

    await t.tap(find.byTooltip('搜索'));
    await t.pumpAndSettle();
    expect(find.text('输入关键词搜索案件和客户'), findsOneWidget);
    expect(find.text('全局搜索'), findsNothing);

    await t.tapAt(const Offset(195, 500));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('新建'));
    await t.pumpAndSettle();
    for (final action in ['新建案件', '新建客户', '新建待办', '新建流水']) {
      expect(find.text(action), findsWidgets);
    }

    await t.tapAt(const Offset(195, 500));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('切换到深色'), findsOneWidget);
    expect(find.text('切换到浅色'), findsNothing);
    await t.tap(find.text('切换到深色'));
    await t.pumpAndSettle();
    expect(t.widget<PrismApp>(find.byType(PrismApp)).themeMode, ThemeMode.dark);
    expect(find.byType(PopupMenu), findsNothing);

    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    expect(find.text('切换到浅色'), findsOneWidget);
    expect(find.text('切换到深色'), findsNothing);
    await t.tap(find.text('切换到浅色'));
    await t.pumpAndSettle();
    expect(
      t.widget<PrismApp>(find.byType(PrismApp)).themeMode,
      ThemeMode.light,
    );
    expect(find.byTooltip('新建'), findsOneWidget);
    expect(find.byTooltip('搜索'), findsOneWidget);
    expect(find.byTooltip('更多'), findsOneWidget);
  });
  testWidgets('手机切换五个主页面时顶栏按钮保持对齐', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    t.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(t.view.reset);
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();

    final actions = find.byType(TonalButtonGroup);
    final homeBounds = t.getRect(actions);
    final dock = find.byType(NavigationDock);
    for (final (tab, leading) in [
      (4, null),
      (1, '展开菜单'),
      (3, '展开菜单'),
      (2, '历史会话'),
    ]) {
      t.widget<NavigationDock>(dock).onSelected(tab);
      await t.pumpAndSettle();
      expect(t.getRect(actions), homeBounds);
      if (leading != null) {
        final button = find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == leading,
        );
        final bounds = t.getRect(button);
        expect(bounds.center.dy, homeBounds.center.dy);
        expect(bounds.height, greaterThanOrEqualTo(kMinInteractiveDimension));
      }
    }
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('手机五个主页面可双向滑动切换，首尾不循环', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();

    Future<void> swipe(double distance, Type page, int index) async {
      await t.dragFrom(const Offset(195, 330), Offset(distance, 0));
      await t.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      final dock = find.byType(NavigationDock);
      if (index == 2) {
        expect(dock, findsNothing);
      } else {
        expect(t.widget<NavigationDock>(dock).selectedIndex, index);
      }
    }

    await swipe(120, Home, 0);
    await swipe(-40, Home, 0);
    await swipe(-120, Cases, 1);
    await swipe(-120, AiPage, 2);
    await swipe(-120, Library, 3);
    await swipe(-120, Profile, 4);
    await swipe(-120, Profile, 4);
    await swipe(120, Library, 3);
    await swipe(120, AiPage, 2);
    await swipe(120, Cases, 1);
    await swipe(120, Home, 0);
  });

  for (final mobile in [true, false]) {
    testWidgets(mobile ? '手机导航' : '桌面分栏', (t) async {
      await t.binding.setSurfaceSize(
        mobile ? const Size(390, 844) : const Size(1300, 850),
      );
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(JurionaApp(api: Stub(), mobile: mobile));
      await t.pumpAndSettle();
      expect(find.text('最近案件'), findsOneWidget);
      void go(int i) {
        if (mobile) {
          t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(i);
        } else {
          t
              .widget<NavigationSidebar>(find.byType(NavigationSidebar))
              .onSelected(i);
        }
      }

      go(1);
      await t.pumpAndSettle();
      expect(find.byType(Cases), findsOneWidget);
      if (mobile) {
        await t.tap(
          find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '展开菜单'),
        );
        await t.pumpAndSettle();
        expect(find.byType(PopupMenu), findsOneWidget);
        await t.tap(find.text('客户管理').last);
        await t.pumpAndSettle();
        expect(find.byType(Clients), findsOneWidget);
      } else {
        expect(find.byType(CaseDetail), findsOneWidget);
      }
      go(mobile ? 2 : 6);
      await t.pumpAndSettle();
      if (mobile) {
        await t.tap(find.bySemanticsLabel('切换到工作'));
        await t.pumpAndSettle();
        expect(find.text('模型'), findsOneWidget);
        await t.drag(find.text('需要我协助处理什么？'), const Offset(-120, 0));
        await t.pumpAndSettle();
      } else {
        await t.tap(find.text('AI 对话').last);
        await t.pumpAndSettle();
        expect(find.text('AI Agent'), findsWidgets);
      }
      go(mobile ? 4 : 9);
      await t.pumpAndSettle();
      expect(find.text('我的邮箱'), findsOneWidget);
      await t.tap(find.text('设置'));
      await t.pumpAndSettle();
      expect(find.text('邮箱授权码'), findsOneWidget);
    });
  }
}
