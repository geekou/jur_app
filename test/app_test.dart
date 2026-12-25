import 'dart:convert';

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
  testWidgets('手机切换模式、选择案件和打开会话抽屉', (t) async {
    await t.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, '普通问题');
    await t.tap(find.text('AI 对话').last);
    await t.pumpAndSettle();
    expect(find.text('普通问题'), findsNothing);
    await t.tap(find.text('关联案件'));
    await t.pumpAndSettle();
    await t.tap(find.text('合同争议'));
    await t.pumpAndSettle();
    expect(find.text('合同争议'), findsOneWidget);
    await t.tap(
      find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '展开菜单'),
    );
    await t.pumpAndSettle();
    expect(find.text('Agent 会话'), findsOneWidget);
    await t.tap(find.text('新建会话').last);
    await t.pumpAndSettle();
    await t.tap(find.text('AI Agent').last);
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
        await t.tap(find.text('客户管理').last);
        await t.pumpAndSettle();
        expect(find.byType(Clients), findsOneWidget);
      } else {
        expect(find.byType(CaseDetail), findsOneWidget);
      }
      go(mobile ? 2 : 6);
      await t.pumpAndSettle();
      await t.tap(find.text('AI 对话').last);
      await t.pumpAndSettle();
      expect(find.text('AI Agent'), findsWidgets);
      go(mobile ? 4 : 9);
      await t.pumpAndSettle();
      expect(find.text('我的邮箱'), findsOneWidget);
      await t.tap(find.text('设置'));
      await t.pumpAndSettle();
      expect(find.text('邮箱授权码'), findsOneWidget);
    });
  }
}
