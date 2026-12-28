import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pdfrx/pdfrx.dart' show PdfViewer;
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _PreviewDirectories extends PathProviderPlatform {
  _PreviewDirectories(this.path);
  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

void _usePreviewDirectory() {
  final root = Directory.systemTemp.createTempSync('juriona-test-preview-');
  final previous = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _PreviewDirectories(root.path);
  addTearDown(() {
    PathProviderPlatform.instance = previous;
    root.deleteSync(recursive: true);
  });
}

Future<void> _settlePreview(WidgetTester t, bool Function() ready) async {
  final watch = Stopwatch()..start();
  while (!ready() &&
      find.text('无法预览').evaluate().isEmpty &&
      watch.elapsed < const Duration(seconds: 15)) {
    await t.pump(const Duration(milliseconds: 40));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(
    ready(),
    isTrue,
    reason: t
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .whereType<String>()
        .join(' · '),
  );
}

class _WorkflowApi extends Stub {
  _WorkflowApi({this.originalFormat = 'docx'});
  final String originalFormat;
  final lawOffsets = <int>[];
  final financeQueries = <Json>[];
  final savedCases = <Json>[];
  final year = DateTime.now().toUtc().add(const Duration(hours: 8)).year;

  @override
  Future<Json> get(String path, [Json? query]) async => switch (path) {
    '/dashboard' => {
      ...await super.get(path),
      'upcomingHearings': [
        {
          'caseId': 'a',
          'title': '开庭：合同争议',
          'hearingAt': '2026-12-29T08:00:00Z',
          'courtName': '第一法庭',
        },
      ],
    },
    '/cases/statistics' => {
      'yearly': [
        {'year': year - 1, 'count': 4},
        {'year': year, 'count': 9},
      ],
      'monthly': [
        {'month': 1, 'count': query!['year'] == year ? 5 : 3},
        {'month': 12, 'count': 1},
      ],
    },
    '/cases/options' => {},
    '/clients/client' => {'id': 'client', 'name': '张三'},
    '/clients/client/cases' => {
      'total': 1,
      'items': [
        {
          'id': 'a',
          'title': '客户关联案件',
          'isEngagementClient': true,
          'partyRoles': ['plaintiff'],
        },
      ],
    },
    '/finance/summary' => {
      ...query!,
      'income': '100.00',
      'expense': '30.00',
      'balance': '70.00',
    },
    '/laws' => _catalog(query!['offset'] as int),
    '/laws/law' => {
      'id': 'law',
      'title': '测试法规',
      'original': {'format': originalFormat, 'status': 'ready'},
    },
    _ => await super.get(path, query),
  };

  Json _catalog(int offset) {
    lawOffsets.add(offset);
    return {
      'items': [
        {
          'id': offset == 0 ? 'law' : 'other',
          'title': offset == 0 ? '测试法规' : '下一页法规',
          'validityStatus': 'in_force',
        },
      ],
      'hasMore': offset == 0,
    };
  }

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    switch (path) {
      case '/clients':
        return [
          {'id': 'client', 'name': '张三'},
        ];
      case '/financial-entries':
        financeQueries.add({...query!});
        return [];
      case '/me/navigation':
        return [
          {
            'id': 'shortcut',
            'title': '打开案件管理',
            'kind': 'app',
            'target': '/cases',
          },
        ];
      case '/bills':
        throw StateError('新版财务不可请求旧账单');
      default:
        return super.items(path, query);
    }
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
    if (method == 'POST' && path == '/cases') {
      savedCases.add(data as Json);
      return {'id': 'new-case'};
    }
    expect(
      (method, path, type),
      ('GET', '/laws/law/content', ResponseType.stream),
    );
    if (originalFormat == 'pdf') {
      final buffer = StringBuffer('%PDF-1.4\n');
      final offsets = <int>[];
      for (final body in [
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 128 128] /Contents 4 0 R >>',
        '<< /Length 0 >>\nstream\n\nendstream',
      ]) {
        offsets.add(buffer.length);
        buffer.writeln('${offsets.length} 0 obj\n$body\nendobj');
      }
      final xref = buffer.length;
      buffer.writeln('xref\n0 5\n0000000000 65535 f ');
      for (final offset in offsets) {
        buffer.writeln('${offset.toString().padLeft(10, '0')} 00000 n ');
      }
      buffer.writeln(
        'trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF',
      );
      return ResponseBody.fromBytes(ascii.encode(buffer.toString()), 200);
    }
    final content = utf8.encode(
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>法规原版正文</w:t></w:r></w:p></w:body></w:document>',
    );
    final docx = Archive()
      ..addFile(ArchiveFile('word/document.xml', content.length, content));
    return ResponseBody.fromBytes(ZipEncoder().encode(docx), 200);
  }
}

Future<void> _start(
  WidgetTester t,
  _WorkflowApi api, {
  bool mobile = false,
}) async {
  await t.binding.setSurfaceSize(
    mobile ? const Size(390, 844) : const Size(1300, 850),
  );
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(JurionaApp(api: api, mobile: mobile));
  await t.pumpAndSettle();
}

Future<void> _sidebar(WidgetTester t, int index) async {
  t.widget<NavigationSidebar>(find.byType(NavigationSidebar)).onSelected(index);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('首页开庭详情、按年统计及客户关联案件使用新版数据', (t) async {
    final api = _WorkflowApi();
    await _start(t, api);
    await t.ensureVisible(find.text('开庭：合同争议'));
    await t.tap(find.text('开庭：合同争议'));
    await t.pumpAndSettle();
    expect(find.byType(CaseDetail), findsOneWidget);
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
    await _sidebar(t, 1);
    await t.tap(find.text('案件统计'));
    await t.pumpAndSettle();
    expect(find.text('9 件  ·  较上年 +5'), findsOneWidget);
    expect(find.text('环比 +4 · 同比 +2'), findsOneWidget);
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
    await _sidebar(t, 2);
    await t.tap(find.text('张三'));
    await t.pumpAndSettle();
    expect(find.text('关联案件 · 1 件'), findsOneWidget);
    expect(find.text('委托客户 · 原告 · 在办'), findsOneWidget);
    await t.tap(find.text('客户关联案件'));
    await t.pumpAndSettle();
    expect(find.byType(CaseDetail), findsOneWidget);
  });

  testWidgets('财务按统一期间和币种查询，不访问旧账单', (t) async {
    final api = _WorkflowApi();
    await _start(t, api);
    await _sidebar(t, 5);
    expect(find.textContaining('结余 70.00'), findsOneWidget);
    await t.tap(find.text('筛选'));
    await t.pumpAndSettle();
    final fields = find.byType(EditableText);
    await t.enterText(fields.at(0), '2026-12-01');
    await t.enterText(fields.at(1), '2026-12-15');
    await t.enterText(fields.at(2), 'usd');
    await t.tap(find.text('应用筛选'));
    await t.pumpAndSettle();
    expect(api.financeQueries.last, {
      'from': '2026-12-01',
      'to': '2026-12-15',
      'currency': 'USD',
    });
    expect(find.text('收支概览 · USD'), findsOneWidget);
  });

  testWidgets('新建案件提交新增字段和选中的委托客户', (t) async {
    final api = _WorkflowApi();
    await _start(t, api);
    await _sidebar(t, 1);
    await t.tap(find.text('新建案件'));
    await t.pumpAndSettle();
    Future<void> fill(String hint, String text) async {
      final field = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.hintText == hint,
      );
      await t.ensureVisible(field);
      await t.pumpAndSettle();
      await t.enterText(field, text);
    }

    await fill('案件名称', '新案');
    await fill('法院案号', '（2026）测试案号');
    await fill('YYYY-MM-DD HH:mm', '2026-12-29 16:30');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final choose = find.text('选择已有客户');
    await t.ensureVisible(choose);
    await t.pumpAndSettle();
    await t.tap(choose);
    await t.pumpAndSettle();
    await t.tap(find.text('张三'));
    await t.pumpAndSettle();
    final save = find.text('保存');
    await t.ensureVisible(save);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(api.savedCases.single['clientId'], 'client');
    expect(api.savedCases.single['courtCaseNumber'], '（2026）测试案号');
    expect(
      api.savedCases.single['hearingAt'],
      DateTime(2026, 12, 29, 16, 30).toUtc().toIso8601String(),
    );
  });

  testWidgets('法规目录分页并在应用内预览受保护的 DOCX 原版', (t) async {
    _usePreviewDirectory();
    final api = _WorkflowApi();
    await _start(t, api);
    await _sidebar(t, 7);
    expect(find.text('现行有效'), findsOneWidget);
    await t.tap(find.text('加载更多法规'));
    await t.pumpAndSettle();
    expect(api.lawOffsets, [0, 1]);
    expect(find.text('下一页法规'), findsOneWidget);
    await t.tap(find.text('测试法规'));
    await t.pumpAndSettle();
    await t.tap(find.text('预览原版 DOCX'));
    final text = find.text('法规原版正文');
    await _settlePreview(t, () => text.evaluate().isNotEmpty);
    expect(text, findsOneWidget);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
  });

  testWidgets('法规原版 PDF 可在应用内渲染', (t) async {
    _usePreviewDirectory();
    await _start(t, _WorkflowApi(originalFormat: 'pdf'));
    await _sidebar(t, 7);
    await t.tap(find.text('测试法规'));
    await t.pumpAndSettle();
    await t.tap(find.text('预览原版 PDF'));
    final viewer = find.byType(PdfViewer);
    bool ready() =>
        viewer.evaluate().isNotEmpty &&
        t.widget<PdfViewer>(viewer).controller?.isReady == true;
    await _settlePreview(t, ready);
    expect(t.widget<PdfViewer>(viewer).controller?.pageCount, 1);
    expect(t.takeException(), isNull);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
  });

  testWidgets('移动端从法规菜单打开常用导航并跳转到案件管理', (t) async {
    await _start(t, _WorkflowApi(), mobile: true);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(3);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('展开菜单'));
    await t.pumpAndSettle();
    await t.tap(find.text('常用导航'));
    await t.pumpAndSettle();
    await t.tap(find.text('打开案件管理'));
    await t.pumpAndSettle();
    expect(find.byType(Cases), findsOneWidget);
  });
}
