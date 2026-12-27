import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

Stream<List<int>> chunks(String body) =>
    Stream.fromIterable(utf8.encode(body).map((byte) => [byte]));

class _PlannerApi extends Stub {
  _PlannerApi(this.month);
  final DateTime month;

  String date(int day, int hour) =>
      DateTime(month.year, month.month, day, hour).toUtc().toIso8601String();

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path != '/calendar-events') return super.items(path, query);
    return [
      {'title': '下午会谈', 'startsAt': date(5, 14), 'endsAt': date(5, 16)},
      {'title': '跨日会议', 'startsAt': date(4, 20), 'endsAt': date(5, 9)},
      {'title': '第六天安排', 'startsAt': date(6, 9)},
    ];
  }
}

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
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(
      find.byKey(const ValueKey('calendar-turning-paper')),
      findsOneWidget,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('15').first);
    await t.pumpAndSettle();
    expect(find.text('清除日期筛选'), findsOneWidget);
  });
  testWidgets('手机台历从底边掀页、标记跨日记录并筛选当日清单', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + 1);
    await t.pumpWidget(JurionaApp(api: _PlannerApi(next), mobile: true));
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('展开菜单'));
    await t.pumpAndSettle();
    await t.tap(find.text('日程待办').last);
    await t.pumpAndSettle();
    await t.tap(find.text('日程'));
    await t.pumpAndSettle();

    Finder cell(int number, int count) {
      final date = DateTime(next.year, next.month, number);
      final key = date.toIso8601String().substring(0, 10);
      return find.bySemanticsLabel('$key，$count 项');
    }

    final fifth = cell(5, 2);
    expect(fifth, findsNothing);
    final edge = find.byKey(const ValueKey('calendar-page-edge'));
    final shortDrag = await t.startGesture(t.getCenter(edge));
    await shortDrag.moveBy(const Offset(0, -24));
    await t.pump(const Duration(milliseconds: 100));
    final turning = find.byKey(const ValueKey('calendar-turning-paper'));
    expect(turning, findsOneWidget);
    await shortDrag.up();
    await t.pumpAndSettle();
    expect(fifth, findsNothing);
    expect(turning, findsNothing);

    final lift = await t.startGesture(t.getCenter(edge));
    await lift.moveBy(const Offset(0, -80));
    await t.pump();
    expect(turning, findsOneWidget);
    expect(
      fifth,
      findsNothing,
    ); // Preview is visible, but dates are not yet interactive.
    await lift.moveBy(const Offset(0, -100));
    await t.pump(const Duration(milliseconds: 100));
    await lift.up();
    await t.pumpAndSettle();
    expect(fifth, findsOneWidget);
    expect(cell(4, 1), findsOneWidget);
    expect(
      find.descendant(
        of: fifth,
        matching: find.byWidgetPredicate(
          (widget) => widget is GlyphIcon && widget.glyph == calendarIcon,
        ),
      ),
      findsOneWidget,
    );
    await t.tap(fifth);
    await t.pumpAndSettle();
    expect(find.text('${next.month} 月 5 日 · 日程'), findsOneWidget);
    expect(find.text('共 2 项'), findsOneWidget);
    expect(find.text('跨日会议'), findsOneWidget);
    expect(find.text('下午会谈'), findsOneWidget);
    expect(find.text('第六天安排'), findsNothing);

    await t.tap(find.text('新增日程'));
    await t.pumpAndSettle();
    final startsAt = DateTime(
      next.year,
      next.month,
      5,
    ).toIso8601String().substring(0, 10);
    expect(find.text('$startsAt 09:00'), findsOneWidget);
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
    expect(find.text('共 2 项'), findsOneWidget);

    await t.tap(cell(7, 0));
    await t.pumpAndSettle();
    expect(find.text('这一天没有日程'), findsOneWidget);
    await t.tap(cell(7, 0));
    await t.pumpAndSettle();
    expect(find.text('全部日程'), findsOneWidget);
    await t.tap(find.text('今天'));
    await t.pumpAndSettle();
    expect(find.text('${now.month} 月 ${now.day} 日 · 日程'), findsOneWidget);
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
