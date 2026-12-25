import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juriona/core/api.dart';
import 'package:juriona/models/mail.dart';

class MailApi extends JurionaApi {
  final calls = <String>[];
  final row = <String, dynamic>{
    'id': 'a',
    'status': 'draft',
    'subject': 'test',
    'to': ['a@example.org'],
  };
  Json response = {'status': 'sent'};
  @override
  Future<List<Json>> items(String path, [Json? query]) async => [row];
  @override
  Future<dynamic> post(String path, Json data, {CancelToken? cancel}) async {
    calls.add(path);
    expect(data, {'confirmed': true});
    return response;
  }
}

void main() {
  test('中文分隔符和重复收件人', () {
    expect(recipients('a@x.com； b@y.org，a@x.com'), ['a@x.com', 'b@y.org']);
    expect(() => recipients('a@x.com\nb@y.org'), throwsA(isA<Failure>()));
  });
  test('未扫描和不可下载的共享材料不能选择', () {
    final x = <String, dynamic>{
      'ownerId': 'u',
      'visibility': 'shared',
      'downloadAllowed': false,
      'latestVersion': {'scanStatus': 'pending', 'id': 'v'},
    };
    expect(attachmentCandidate(x, 'u', true), isFalse);
    x['latestVersion']['scanStatus'] = 'passed';
    expect(attachmentCandidate(x, 'v', false), isFalse);
    expect(attachmentCandidate(x, 'v', true), isTrue);
    expect(attachmentCandidate(x, 'u', false), isTrue);
  });
  test('发送状态不明只允许人工核实，禁止重发', () async {
    final api = MailApi()..response = {'code': 'MAIL_SENT_STATUS_UNKNOWN'};
    expect(await submitDraft(api, api.row), 'sent_unknown');
    api.row['status'] = 'sent_unknown';
    api.response = {'status': 'sent'};
    expect(await submitDraft(api, api.row), 'sent');
    expect(api.calls, ['/mail/drafts/a/send', '/mail/drafts/a/resolve-sent']);
  });
  test('拒绝提交已变更或正在发送的草稿', () async {
    final api = MailApi();
    await expectLater(
      submitDraft(api, {...api.row, 'subject': 'old'}),
      throwsA(isA<Failure>()),
    );
    api.row['status'] = 'sending';
    await expectLater(submitDraft(api, api.row), throwsA(isA<Failure>()));
    expect(api.calls, isEmpty);
  });
}
