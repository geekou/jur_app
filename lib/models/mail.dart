import '../core/api.dart';

List<String> recipients(String? raw) {
  if (raw == null || raw.trim().isEmpty) return [];
  if (raw.contains(RegExp(r'[\r\n]'))) throw const Failure('邮箱地址中不能有换行');
  final addresses = raw
      .split(RegExp('[,，;；]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet();
  if (addresses.any((e) => !RegExp(r'^[^\s@<>]+@[^\s@<>]+$').hasMatch(e))) {
    throw const Failure('请用逗号分隔完整的邮箱地址');
  }
  return addresses.toList();
}

String addresses(Object? list) => list is List ? list.join(', ') : '';
const mailStates = {
  'draft': '草稿',
  'sending': '发送中',
  'sent': '已发送',
  'sent_unknown': '待核实',
};

bool attachmentCandidate(Json document, String userId, bool caseOwner) {
  final version = document['latestVersion'];
  if (version is! Map ||
      version['scanStatus'] != 'passed' ||
      version['id'] == null) {
    return false;
  }
  return document['ownerId'] == userId ||
      (document['visibility'] == 'shared' &&
          (caseOwner || document['downloadAllowed'] == true));
}

/// The backend can return HTTP 202 for both successful and uncertain delivery.
/// Never resubmit on timeout. Check the latest visible draft before sending.
Future<String> submitDraft(JurionaApi api, Json snapshot) async {
  final id = snapshot['id'];
  final status = snapshot['status'];
  if (status != 'draft' && status != 'sent_unknown') {
    throw const Failure('此邮件无法再次提交');
  }
  final rows = await api.items('/mail/drafts');
  final latest = rows.where((x) => x['id'] == id).firstOrNull;
  if (latest == null ||
      [
        'status',
        'updatedAt',
        'caseId',
        'subject',
        'body',
      ].any((k) => snapshot[k] != latest[k]) ||
      ['to', 'cc'].any((k) => addresses(snapshot[k]) != addresses(latest[k]))) {
    throw const Failure('草稿已变更或不可用，请刷新后重新核对');
  }
  final action = status == 'sent_unknown' ? 'resolve-sent' : 'send';
  final result = await api.post('/mail/drafts/$id/$action', {
    'confirmed': true,
  });
  return result is Map && result['status'] == 'sent' ? 'sent' : 'sent_unknown';
}
