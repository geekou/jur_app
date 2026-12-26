import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _CreateApi extends Stub {
  final saved = Completer<void>();
  final requests = <(String, String, Object?)>[];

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
    requests.add((method, path, data));
    await saved.future;
    return <String, dynamic>{};
  }
}

Future<void> openSheet(WidgetTester t, String label) async {
  await t.tap(find.byTooltip('新建'));
  await t.pumpAndSettle();
  await t.tap(
    find.descendant(of: find.byType(PopupMenu), matching: find.text(label)),
  );
  await t.pumpAndSettle();
  expect(find.byType(PopupMenu), findsNothing);
  expect(find.byType(Home), findsOneWidget);
  expect(find.byType(SheetDragHandle), findsOneWidget);
  expect(
    find.descendant(of: find.byType(SheetToolBar), matching: find.text(label)),
    findsOneWidget,
  );
  expect(
    ModalRoute.of(t.element(find.byType(Editor))),
    isA<SnapSheetRoute<bool>>(),
  );
}

void main() {
  for (final mobile in [true, false]) {
    testWidgets('${mobile ? '移动端' : '桌面端'}快捷新建共用胶囊按钮和底部表单', (t) async {
      await t.binding.setSurfaceSize(
        mobile ? const Size(360, 740) : const Size(1280, 840),
      );
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(JurionaApp(api: Stub(), mobile: mobile));
      await t.pumpAndSettle();
      final group = find.byType(TonalButtonGroup);
      for (final action in ['新建', '搜索', '更多']) {
        expect(
          find.descendant(of: group, matching: find.byTooltip(action)),
          findsOneWidget,
        );
      }
      final home = t.element(find.byType(Home));
      for (final item in const {
        '新建案件': 'title',
        '新建客户': 'name',
        '新建待办': 'title',
        '新建流水': 'entryType',
      }.entries) {
        await openSheet(t, item.key);
        expect(
          t.widget<Editor>(find.byType(Editor)).fields.first.id,
          item.value,
        );
        await t.tap(find.byTooltip('关闭'));
        await t.pumpAndSettle();
        expect(find.byType(Editor), findsNothing);
        expect(t.element(find.byType(Home)), same(home));
      }
    });
  }
  testWidgets('新建待办：键盘避让、保存期间阻止关闭、完成后回到首页', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(375, 710);
    addTearDown(t.view.reset);
    final api = _CreateApi();
    await t.pumpWidget(JurionaApp(api: api, mobile: true));
    await t.pumpAndSettle();
    await openSheet(t, '新建待办');
    final title = find
        .descendant(
          of: find.byType(Editor),
          matching: find.byType(EditableText),
        )
        .first;
    await t.enterText(title, '提交材料');
    t.view.viewInsets = const FakeViewPadding(bottom: 270);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('保存'));
    await t.pumpAndSettle();
    await t.tap(find.text('保存'));
    await t.pump();
    expect(api.requests.single.$1, 'POST');
    expect(api.requests.single.$2, '/tasks');
    expect((api.requests.single.$3 as Json)['title'], '提交材料');
    await t.tap(find.byTooltip('关闭'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Editor), findsOneWidget);
    t.view.resetViewInsets();
    api.saved.complete();
    await t.pumpAndSettle();
    expect(find.byType(Editor), findsNothing);
    expect(find.byType(Home), findsOneWidget);
  });
}
