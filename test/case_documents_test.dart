import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/application.dart';
import 'package:prism_ui/prism_ui.dart' show FilledButton;

import 'app_test.dart' show Stub;

class _DocumentsApi extends Stub {
  _DocumentsApi({this.caseOwner = false});

  static const root = '/cases/a';
  final bool caseOwner;
  final folders = <Json>[];
  final documents = <Json>[];
  String? uploadedFolder;
  int downloads = 0;

  @override
  Future<Json> get(String path, [Json? query]) async {
    final row = await super.get(path, query);
    return path == root && !caseOwner
        ? {...row, 'ownerId': 'another-user'}
        : row;
  }

  @override
  Future<List<Json>> items(String path, [Json? query]) async => switch (path) {
    '$root/document-folders' => List.of(folders),
    '$root/documents' => documents.map((doc) => {...doc}).toList(),
    _ => await super.items(path, query),
  };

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
    switch ((method, path)) {
      case ('POST', '$root/document-folders'):
        final folder = {'id': 'folder', 'name': (data as Json)['name']};
        folders.add(folder);
        return folder;
      case ('POST', '$root/documents'):
        final form = data as FormData;
        final fields = Map.fromEntries(form.fields);
        uploadedFolder = fields['folderId'];
        documents.add({
          'id': 'doc',
          'folderId': uploadedFolder,
          'ownerId': 'u',
          'title': fields['title'],
          'visibility': fields['visibility'],
          'latestVersion': {
            'id': 'ver',
            'filename': form.files.single.value.filename,
            'versionNumber': 1,
            'contentType': 'text/plain',
            'byteSize': 3,
            'scanStatus': 'passed',
          },
        });
        return {'id': 'doc'};
      case ('PATCH', '/documents/doc'):
        expect(data, {'title': '改名后的合同'});
        documents.single.addAll(data as Json);
        return documents.single;
      case ('GET', '/documents/doc/content'):
        expect(type, ResponseType.bytes);
        downloads++;
        return Uint8List.fromList([1, 2, 3]);
    }
    throw StateError('Unexpected request $method $path');
  }
}

void main() {
  testWidgets('本人主办案件的私人材料可预览和下载，但没有 OCR 入口', (t) async {
    final api = _DocumentsApi(caseOwner: true);
    api.documents.add({
      'id': 'doc',
      'ownerId': 'u',
      'title': '私人合同',
      'visibility': 'private',
      'latestVersion': {
        'id': 'ver',
        'filename': 'contract.txt',
        'scanStatus': 'passed',
      },
    });
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: api, mobile: true));
    await t.pumpAndSettle();
    await t.tap(find.text('合同争议'));
    await t.pumpAndSettle();
    await t.tap(find.text('案件材料'));
    await t.pumpAndSettle();
    await t.tap(find.text('私人合同'));
    await t.pumpAndSettle();
    expect(find.text('在线预览'), findsOneWidget);
    expect(find.text('下载到本机'), findsOneWidget);
    expect(find.text('文字识别 OCR'), findsNothing);
  });

  testWidgets('协作案件可建文件夹、上传和就地改名，材料保存到所选本机文件且无 OCR', (t) async {
    final directory = Directory.systemTemp.createTempSync(
      'juriona-document-test-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final source = File('${directory.path}/contract.txt')
      ..writeAsStringSync('合同');
    final saved = File('${directory.path}/saved.txt');
    final messenger = t.binding.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openFile') return [source.path];
      expect(call.method, 'getSavePath');
      expect(call.arguments['suggestedName'], '改名后的合同.txt');
      return saved.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final api = _DocumentsApi();
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(JurionaApp(api: api, mobile: true));
    await t.pumpAndSettle();
    await t.tap(find.text('合同争议'));
    await t.pumpAndSettle();
    await t.tap(find.text('案件材料'));
    await t.pumpAndSettle();

    await t.tap(find.text('新建文件夹'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText), '证据');
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    await t.tap(find.text('证据'));
    await t.pumpAndSettle();
    await t.tap(find.text('上传材料'));
    await t.pumpAndSettle();
    await t.tap(find.text('确认上传'));
    for (var i = 0; i < 30 && api.uploadedFolder == null; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
    }
    expect(api.uploadedFolder, 'folder');
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('重命名材料：contract.txt'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText), '改名后的合同');
    await t.tap(find.byTooltip('保存名称'));
    await t.pumpAndSettle();
    await t.tap(find.text('改名后的合同'));
    await t.pumpAndSettle();
    expect(find.text('文字识别 OCR'), findsNothing);
    final button = find.ancestor(
      of: find.text('下载到本机'),
      matching: find.byType(FilledButton),
    );
    await t.tap(button);
    final notice = find.text('已保存到本机');
    for (var i = 0; i < 30 && notice.evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
    }
    expect(api.downloads, 1);
    expect(saved.readAsBytesSync(), [1, 2, 3]);
    expect(notice, findsOneWidget);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
  });
}
