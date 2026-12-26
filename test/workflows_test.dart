import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

Stream<List<int>> chunks(String body) =>
    Stream.fromIterable(utf8.encode(body).map((byte) => [byte]));
void main() {
  test('流式聊天跨字节累加正文，忽略分析事件', () async {
    expect(
      await chatDeltas(
        chunks(
          'event: reasoning.delta\ndata: {"text":"不要展示"}\n\nevent: message.delta\ndata: {"text":"原告"}\n\nevent: chat.completed\ndata: {}\n\n',
        ),
      ).join(),
      '原告',
    );
  });
  test('断开和拒答都不能视为成功', () async {
    for (final s in [
      '',
      'event: chat.failed\ndata: {"code":"CHAT_REFUSED"}\n\n',
    ]) {
      await expectLater(chatDeltas(chunks(s)).join(), throwsA(isA<Failure>()));
    }
  });
  test('不使用浮点数换算分和基点', () {
    expect(minorUnits(5), '0.05');
    expect(minorUnits('1234567890123456789'), '12345678901234567.89');
  });
  testWidgets('桌面日历切换月份和日期筛选', (t) async {
    await t.binding.setSurfaceSize(const Size(1150, 830));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: false));
    await t.pumpAndSettle();
    t.widget<NavigationSidebar>(find.byType(NavigationSidebar)).onSelected(3);
    await t.pumpAndSettle();
    expect(find.byType(MonthView), findsOneWidget);
    await t.tap(
      find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '下个月'),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('15').first);
    await t.pumpAndSettle();
    expect(find.text('清除日期筛选'), findsOneWidget);
  });
  testWidgets('横屏键盘打开时 AI 输入栏不溢出', (t) async {
    await t.binding.setSurfaceSize(const Size(812, 375));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: Stub(), mobile: true));
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 200);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
