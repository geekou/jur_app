import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_test.dart' show Stub;

class _AdminApi extends Stub {
  _AdminApi(this.canManage);
  final bool canManage;
  final requests = <(String, String, Object?)>[];
  String userStatus = 'active';

  @override
  Future<Json?> restore() async => {
    ...?await super.restore(),
    'role': canManage ? 'lawyer' : 'admin',
    'isAdmin': canManage,
  };

  @override
  Future<List<Json>> items(String path, [Json? query]) async {
    if (path != '/admin/users') return super.items(path, query);
    return [
      {
        'id': 'lawyer',
        'displayName': '李律师',
        'email': 'li@example.org',
        'status': userStatus,
      },
    ];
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
    requests.add((method, path, data));
    if (path == '/admin/invitations') {
      return {
        'email': (data as Json)['email'],
        'token': 'test-invitation',
        'expiresAt': '2027-01-05T08:00:00Z',
      };
    }
    if (path == '/admin/users/lawyer/status') {
      userStatus = (data as Json)['status'] as String;
      return {'id': 'lawyer', 'status': userStatus};
    }
    throw StateError('Unexpected request $method $path');
  }
}

Future<void> _settings(WidgetTester t, _AdminApi api) async {
  await t.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(JurionaApp(api: api, mobile: true));
  await t.pumpAndSettle();
  t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(4);
  await t.pumpAndSettle();
  await t.tap(find.text('设置'));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('没有 isAdmin 权限时不显示管理员设置，即使 role 为 admin', (t) async {
    final api = _AdminApi(false);
    await _settings(t, api);
    expect(find.text('管理员设置'), findsNothing);
    expect(api.requests, isEmpty);
  });

  testWidgets('有权限的律师能进入管理员设置、生成邀请码并确认停用账号', (t) async {
    final api = _AdminApi(true);
    await _settings(t, api);
    final entry = find.text('管理员设置');
    await t.ensureVisible(entry);
    await t.tap(entry);
    await t.pumpAndSettle();

    await t.tap(find.text('生成邀请码'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText), 'new@example.org');
    await t.tap(find.text('生成邀请码').last);
    await t.pumpAndSettle();
    expect(find.text('test-invitation'), findsOneWidget);
    final (method, path, body) = api.requests.single;
    expect((method, path), ('POST', '/admin/invitations'));
    expect(body, {'email': 'new@example.org'});
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();

    await t.tap(find.text('用户管理'));
    await t.pumpAndSettle();
    await t.tap(find.text('李律师'));
    await t.pumpAndSettle();
    await t.tap(find.text('停用账号'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(api.userStatus, 'active');
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('停用账号'),
      ),
    );
    await t.pumpAndSettle();
    expect(api.userStatus, 'disabled');
    expect(find.text('li@example.org · 已停用'), findsOneWidget);
  });
}
