import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef Json = Map<String, dynamic>;

class Failure implements Exception {
  const Failure(this.message);
  final String message;
  @override
  String toString() => message;
}

String normalize(String address) {
  var raw = address.trim();
  if (raw.isEmpty || raw.contains(RegExp(r'[\s\\]'))) {
    throw const Failure('请输入有效的后端地址');
  }
  if (!raw.contains('://')) {
    raw = 'https://$raw';
  }
  final u = Uri.tryParse(raw);
  if (u == null ||
      !['https', 'http'].contains(u.scheme) ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment ||
      u.port > 65535) {
    throw const Failure('请检查服务器地址和端口');
  }
  final root = u.toString().replaceFirst(RegExp(r'/+$'), '');
  return root.endsWith('/api/v1') ? root : '$root/api/v1';
}

String explain(Object e) {
  if (e is Failure) {
    return e.message;
  }
  if (e is DioException) {
    final status = e.response?.statusCode;
    if (status == 403 || status == 404) {
      return '无法访问此资源';
    }
    if (status == 401) {
      return '登录信息无效，请重新登录';
    }
    if (status == 429) {
      return '请求频繁，请稍后再试';
    }
    if (CancelToken.isCancel(e)) {
      return '已停止';
    }
    final body = e.response?.data;
    if (body is Map) {
      return switch (body['code']) {
        'CHAT_PROFILE_REQUIRED' ||
        'CHAT_PROFILE_INVALID' => '请在「我的 → 设置」配置 AI 服务',
        'MAIL_ATTACHMENTS_TOO_LARGE' => '附件合计超过限制，请减少附件或分批发送',
        'MAIL_MESSAGE_TOO_LARGE' => '编码后整封邮件过大，请缩短正文或分批发送',
        'MAIL_PROVIDER_SIZE_LIMIT' => '邮件超过邮箱服务商大小限制',
        'INVALID_MAIL_ADDRESS' => '请检查收件人和抄送邮箱格式',
        'DOCUMENT_SCAN_REQUIRED' => '材料尚未通过扫描',
        'INVALID_DOCUMENT_FOLDER_NAME' => '文件夹名称须为 1–120 个字符，不能包含斜杠或控制字符',
        'DOCUMENT_FOLDER_EXISTS' => '本案件已有同名文件夹',
        'FLK_DISABLED' => '服务器尚未启用国家法律法规数据库同步',
        'FLK_CATALOG_FAILED' => '无法读取官方法规目录，请稍后重试',
        'LAST_ADMIN' => '不能停用最后一个启用的管理员账号',
        'BACKUP_NOT_READY' => '只能对已成功的备份进行恢复校验',
        'SECRET_MANAGER_UNAVAILABLE' => '暂时无法读取密钥管理状态',
        'KEY_ROTATION_UNAVAILABLE' => '当前服务器无法轮换密钥',
        'INVALID_DATE_RANGE' => '开始日期不能晚于结束日期',
        'DRAFT_ALREADY_SENDING' => '草稿状态已改变，请刷新后核实发送结果',
        'MAIL_SEND_FAILED' => '发送失败，请先在邮箱核实投递结果',
        'CHAT_BUSY' => '当前会话正在生成回复',
        'AI_SESSION_BUSY' => '此 Agent 会话有排队或执行中的任务，请等待结束或先停止任务',
        'AI_MODEL_UNAVAILABLE' => '该模型不可用，请重新选择模型',
        'AI_ATTACHMENT_MODEL_REQUIRED' => '临时附件需要 deepseek-flash 模型',
        'AI_ATTACHMENT_UNAVAILABLE' => '临时附件不可用或已过期，请重试上传',
        'AI_ATTACHMENT_TOO_LARGE' => '单个附件不能超过 8 MiB',
        'AI_ATTACHMENT_UNSUPPORTED' => '当前文件格式不受支持',
        'AI_ATTACHMENT_UPLOAD_FAILED' => 'DeepSeek 未能处理附件，可保留草稿重试',
        'CHAT_SEARCH_UNAVAILABLE' => '智能搜索需要官方 DeepSeek 服务与 deepseek-flash 模型',
        'PUBLIC_SEARCH_CONFIRMATION_REQUIRED' => '请在输入框开启智能搜索后再发送',
        'EXTERNAL_CONFIRMATION_REQUIRED' => '请先确认允许外发附件',
        'PAYMENT_EXCEEDS_BALANCE' => '付款金额超过未收余额',
        'INVALID_PASSWORD' => '请检查密码，至少需要 10 个字符',
        _ => '操作失败：${body['code'] ?? status}',
      };
    }
    return status == null ? '连接失败，请检查网络和后端地址。提交超时请先核实结果。' : '请求失败（$status）';
  }
  return '无法完成操作，请检查输入、服务版本或设备权限';
}

class JurionaApi {
  JurionaApi({Dio? client})
    : dio =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 65),
              followRedirects: false,
            ),
          );
  final Dio dio;
  final storage = const FlutterSecureStorage();
  String base = '', _access = '', _refresh = '';
  int _epoch = 0, _serial = 0;
  Future<void>? _rotating;
  void Function()? onExpired;
  bool get active => _access.isNotEmpty;
  Future<Json?> restore() async {
    base = await storage.read(key: 'juriona.server') ?? '';
    final raw = await storage.read(key: 'juriona.session');
    if (raw == null) {
      return null;
    }
    final session = jsonDecode(raw) as Json;
    base = normalize(session['server']);
    _access = session['access'];
    _refresh = session['refresh'];
    return get('/me');
  }

  Future<Json> authenticate(String address, bool register, Json data) async {
    final url = normalize(address);
    final result = await dio.post(
      '$url/auth/${register ? 'register' : 'login'}',
      data: data,
      options: Options(followRedirects: false),
    );
    final body = result.data as Json;
    if (body['user'] is! Json) {
      throw const Failure('请确认后端地址指向 Juriona 服务');
    }
    await storage.write(key: 'juriona.server', value: url);
    await _accept(url, body, ++_epoch);
    return body['user'];
  }

  Future<void> _accept(String url, Json data, int epoch) async {
    final a = data['accessToken'] as String, r = data['refreshToken'] as String;
    if (epoch != _epoch || a.isEmpty || r.isEmpty) {
      throw const Failure('登录已失效');
    }
    await storage.write(
      key: 'juriona.session',
      value: jsonEncode({'server': url, 'access': a, 'refresh': r}),
    );
    if (epoch != _epoch) {
      throw const Failure('登录已失效');
    }
    base = url;
    _access = a;
    _refresh = r;
  }

  Future<void> clear({bool revoke = false}) async {
    final token = _access, url = base;
    _epoch++;
    _access = '';
    _refresh = '';
    _rotating = null;
    try {
      await storage.delete(key: 'juriona.session');
    } finally {
      onExpired?.call();
    }
    if (revoke && token.isNotEmpty) {
      try {
        await dio.post(
          '$url/auth/logout',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
      } on DioException {
        return;
      }
    }
  }

  Future<void> _rotate(int epoch) async {
    try {
      final res = await dio.post(
        '$base/auth/refresh',
        data: {'refreshToken': _refresh},
      );
      await _accept(base, res.data, epoch);
    } catch (e) {
      if (epoch == _epoch) {
        await clear();
      }
      rethrow;
    } finally {
      if (epoch == _epoch) {
        _rotating = null;
      }
    }
  }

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
    final epoch = _epoch;
    for (var attempt = 0; ; attempt++) {
      final token = _access;
      if (!active || epoch != _epoch) {
        throw const Failure('请重新登录');
      }
      try {
        final res = await dio.request(
          '$base$path',
          data: data is FormData ? data.clone() : data,
          queryParameters: query,
          cancelToken: cancel,
          onSendProgress: onSendProgress,
          options: Options(
            method: method,
            responseType: type,
            followRedirects: false,
            receiveTimeout: path == '/ai/attachments'
                ? const Duration(minutes: 3)
                : null,
            headers: {
              'Authorization': 'Bearer $token',
              'X-Request-ID':
                  '${DateTime.now().microsecondsSinceEpoch}-${_serial++}',
              ...?headers,
            },
          ),
        );
        if (epoch != _epoch) {
          throw const Failure('会话已结束');
        }
        return res.data;
      } on DioException catch (e) {
        if (e.response?.statusCode != 401 || epoch != _epoch) {
          rethrow;
        }
        if (attempt > 0) {
          await clear();
          rethrow;
        }
        if (token == _access) {
          await (_rotating ??= _rotate(epoch));
        }
      }
    }
  }

  Future<Json> get(String path, [Json? query]) async =>
      await request('GET', path, query: query) as Json;
  Future<List<Json>> items(String path, [Json? query]) async =>
      ((await get(path, query))['items'] as List? ?? []).cast<Json>();
  Future<dynamic> post(String path, Json body, {CancelToken? cancel}) =>
      request('POST', path, data: body, cancel: cancel);
  Stream<String> chat(
    String id,
    String text,
    CancelToken cancel, {
    String? thinking,
    bool webSearch = false,
    List<String> attachmentIds = const [],
    void Function(String, Json)? onEvent,
  }) async* {
    final ResponseBody result;
    try {
      result = await request(
        'POST',
        '/ai/chats/$id/messages',
        data: {
          'message': text,
          'stream': true,
          'thinking': ?thinking,
          if (webSearch) ...{'webSearch': true, 'publicSearchConfirmed': true},
          if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
        },
        type: ResponseType.stream,
        cancel: cancel,
      ) as ResponseBody;
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is ResponseBody) {
        try {
          final text = await utf8.decoder.bind(body.stream).join();
          e.response!.data = jsonDecode(text);
        } on FormatException {
          // Keep the HTTP error status if the proxy did not return JSON.
        }
      }
      rethrow;
    }
    final mime = result.headers['content-type']?.firstOrNull ?? '';
    if (mime.toLowerCase().contains('json')) {
      final data =
          jsonDecode(await utf8.decoder.bind(result.stream).join()) as Json;
      if (data['answer'] is! String) throw const Failure('没有收到有效回复');
      if (data['sources'] is List) onEvent?.call('search.completed', data);
      yield data['answer'] as String;
      return;
    }
    yield* chatDeltas(result.stream, onEvent: onEvent);
  }

  Stream<(String, Json, String)> events(
    String id,
    String last,
    CancelToken cancel,
  ) async* {
    final response = await request(
      'GET',
      '/ai/runs/$id/events',
      type: ResponseType.stream,
      cancel: cancel,
      headers: {
        'Accept': 'text/event-stream',
        if (last.isNotEmpty) 'Last-Event-ID': last,
      },
    ) as ResponseBody;
    yield* parseEvents(response.stream);
  }
}

Stream<(String, Json, String)> parseEvents(Stream<List<int>> source) async* {
  var name = '', id = '';
  final lines = <String>[];
  await for (final line
      in source.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (lines.isNotEmpty) {
        yield (name, jsonDecode(lines.join('\n')) as Json, id);
        lines.clear();
      }
      name = '';
    } else if (line.startsWith('id:')) {
      id = line.substring(3).trim();
    } else if (line.startsWith('event:')) {
      name = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      lines.add(line.substring(5).trimLeft());
    }
  }
}

Stream<String> chatDeltas(
  Stream<List<int>> source, {
  void Function(String, Json)? onEvent,
}) async* {
  await for (final (name, data, _) in parseEvents(source)) {
    onEvent?.call(name, data);
    switch (name) {
      case 'message.delta':
        yield data['text'] as String;
      case 'chat.failed':
        throw Failure(
          data['code'] == 'CHAT_REFUSED'
              ? '模型拒绝了本次请求'
              : '本次回答未保存：${data['code']}',
        );
      case 'chat.completed':
        if (data['finishReason'] == 'length') yield '\n\n（已达到回复长度上限）';
        return;
    }
  }
  throw const Failure('连接中断，请核对历史记录，避免重复计费');
}
