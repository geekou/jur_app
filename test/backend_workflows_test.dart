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
  _WorkflowApi({
    this.originalFormat = 'docx',
    this.originalStatus = 'ready',
    this.admin = false,
  });
  final String originalFormat;
  final bool admin;
  String originalStatus;
  int originalRequests = 0, contentRequests = 0;
  int syncStatusRequests = 0;
  final syncRequests = <Json>[];
  Json syncState = {
    'localTotal': 82,
    'latestJob': {
      'jobId': 'previous-sync',
      'status': 'failed',
      'lastSyncedPage': 3,
      'canResume': true,
      'progress': {
        'q': '合同',
        'pageSize': 20,
        'nextPage': 4,
        'pagesSynced': 3,
        'synced': 60,
        'total': 120,
      },
      'errorMessage': '官网暂时不可用',
    },
  };
  final lawQueries = <Json>[];
  final financeQueries = <Json>[];
  final savedCases = <Json>[];
  final year = DateTime.now().toUtc().add(const Duration(hours: 8)).year;

  @override
  Future<Json?> restore() async => {
    ...?await super.restore(),
    'isAdmin': admin,
  };

  @override
  Future<Json> get(String path, [Json? query]) async => switch (path) {
    '/admin/laws/sync/status' => _syncStatus(),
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
    '/laws' => _catalog(query!),
    '/laws/law' => {
      'id': 'law',
      'title': '测试法规',
      'sourceUrl': 'https://flk.npc.gov.cn/',
      'original': {'format': originalFormat, 'status': originalStatus},
    },
    _ => await super.get(path, query),
  };

  Json _syncStatus() {
    syncStatusRequests++;
    return syncState;
  }

  Json _catalog(Json query) {
    lawQueries.add({...query});
    final offset = query['offset'] as int;
    final type = query['documentType'];
    return {
      'items': [
        {
          'id': offset == 0 ? 'law' : 'other',
          'title': type == '行政法规'
              ? '测试条例'
              : offset == 0
              ? '测试法规'
              : '下一页法规',
          'documentType': type ?? '法律',
          'validityStatus': 'in_force',
        },
      ],
      'hasMore': type == null && offset == 0,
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
    if (method == 'POST' && path == '/laws/law/download') {
      originalRequests++;
      originalStatus = 'ready';
      return {'status': 'queued', 'jobId': 'original-job'};
    }
    if (method == 'POST' && path == '/admin/laws/sync/batch') {
      syncRequests.add(data as Json);
      final job = {
        'jobId': 'resumed-sync',
        'status': 'queued',
        'progress': {'nextPage': 4},
      };
      syncState = {...syncState, 'latestJob': job};
      return job;
    }
    expect(
      (method, path, type),
      ('GET', '/laws/law/content', ResponseType.stream),
    );
    contentRequests++;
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

  testWidgets('法规目录分页，首次打开详情自动下载并在原文链接下显示 DOCX', (t) async {
    _usePreviewDirectory();
    final api = _WorkflowApi(originalStatus: 'not_downloaded');
    await _start(t, api);
    await _sidebar(t, 7);
    expect(find.text('法律 · 现行有效'), findsOneWidget);
    await t.tap(find.text('下一页'));
    await t.pumpAndSettle();
    expect(api.lawQueries.map((query) => query['offset']), [0, 10]);
    expect(find.text('第 2 页'), findsOneWidget);
    expect(find.text('下一页法规'), findsOneWidget);
    expect(find.text('测试法规'), findsNothing);
    expect(
      t.widget<TonalButton>(find.widgetWithText(TonalButton, '下一页')).onPressed,
      isNull,
    );
    await t.tap(find.text('上一页'));
    await t.pumpAndSettle();
    expect(find.text('第 1 页'), findsOneWidget);
    expect(api.lawQueries.last['offset'], 0);
    await t.tap(find.text('测试法规'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(api.originalRequests, 1);
    expect(find.text('正在准备法规原版…'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    final text = find.text('法规原版正文');
    await _settlePreview(t, () => text.evaluate().isNotEmpty);
    expect(text, findsOneWidget);
    expect(
      t.getTopLeft(text).dy,
      greaterThan(t.getBottomLeft(find.text('查看原文')).dy),
    );
    expect(api.originalRequests, 1);
    expect(api.contentRequests, 1);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
  });

  testWidgets('已有 PDF 自动嵌入详情，不重复创建下载任务', (t) async {
    _usePreviewDirectory();
    final api = _WorkflowApi(originalFormat: 'pdf');
    await _start(t, api);
    await _sidebar(t, 7);
    await t.tap(find.text('测试法规'));
    final viewer = find.byType(PdfViewer);
    bool ready() =>
        viewer.evaluate().isNotEmpty &&
        t.widget<PdfViewer>(viewer).controller?.isReady == true;
    await _settlePreview(t, ready);
    expect(t.widget<PdfViewer>(viewer).controller?.pageCount, 1);
    expect(find.text('法规详情'), findsOneWidget);
    expect(
      t.getTopLeft(viewer).dy,
      greaterThan(t.getBottomLeft(find.text('查看原文')).dy),
    );
    expect(api.originalRequests, 0);
    expect(api.contentRequests, 1);
    expect(t.takeException(), isNull);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
  });

  testWidgets('没有可下载的法规原版时保留官网入口，不创建任务', (t) async {
    final api = _WorkflowApi(originalStatus: 'unavailable');
    await _start(t, api);
    await _sidebar(t, 7);
    await t.tap(find.text('测试法规'));
    await t.pumpAndSettle();
    expect(find.text('查看原文'), findsOneWidget);
    expect(find.text('暂无可下载的官方原版。'), findsOneWidget);
    expect(api.originalRequests, 0);
    expect(api.contentRequests, 0);
  });

  testWidgets('切换法规类别重置分页，并与搜索词一起发送给服务器', (t) async {
    final api = _WorkflowApi();
    await _start(t, api);
    await _sidebar(t, 7);
    await t.tap(find.text('下一页'));
    await t.pumpAndSettle();
    expect(api.lawQueries.last['offset'], 10);
    final control = find.byType(SegmentedControl<String>);
    t.widget<SegmentedControl<String>>(control).onChanged('行政法规');
    await t.pumpAndSettle();
    expect(api.lawQueries.last, {
      'q': '',
      'documentType': '行政法规',
      'limit': 10,
      'offset': 0,
    });
    expect(find.text('第 1 页'), findsOneWidget);
    expect(find.text('测试条例'), findsOneWidget);
    expect(find.text('下一页法规'), findsNothing);
    await t.enterText(find.byType(EditableText), '民法典');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(api.lawQueries.last, {
      'q': '民法典',
      'documentType': '行政法规',
      'limit': 10,
      'offset': 0,
    });
    t.widget<SegmentedControl<String>>(control).onChanged('');
    await t.pumpAndSettle();
    expect(api.lawQueries.last, {'q': '民法典', 'limit': 10, 'offset': 0});
  });

  testWidgets('打开法规同步页读取服务器进度，并用旧参数从下一页续跑', (t) async {
    final api = _WorkflowApi(admin: true);
    await _start(t, api);
    await _sidebar(t, 7);
    await t.tap(find.text('同步国家法律法规数据库'));
    await t.pumpAndSettle();
    expect(api.syncStatusRequests, 1);
    expect(find.text('已入库 82 个法规版本'), findsOneWidget);
    expect(find.text('本次已处理 3 页 · 60 / 120 条'), findsOneWidget);
    expect(find.text('最后成功页：第 3 页'), findsOneWidget);
    expect(find.text('官网暂时不可用'), findsOneWidget);
    await t.tap(find.text('从第 4 页继续同步'));
    await t.pumpAndSettle();
    expect(api.syncRequests.single, {'q': '合同', 'page': 4, 'pageSize': 20});
    expect(find.text('任务编号：resumed-sync'), findsOneWidget);
    expect(find.text('发起目录同步'), findsNothing);
    api.syncState = {
      'localTotal': 102,
      'latestJob': {
        'jobId': 'resumed-sync',
        'status': 'completed',
        'lastSyncedPage': 4,
        'canResume': false,
      },
    };
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('已入库 102 个法规版本'), findsOneWidget);
    expect(find.text('同步完成'), findsOneWidget);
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
