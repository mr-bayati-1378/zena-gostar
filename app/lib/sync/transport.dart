/// راه حرف زدن با سرور همگام‌سازی. رابط جداست تا در تست بدون شبکه هم بشود
/// دو دستگاه را با هم همگام کرد.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// نشانی سرور و کلید یک کسب‌وکار. با کد اتصال به دستگاه دوم می‌رسد.
class SyncConfig {
  const SyncConfig({
    required this.serverUrl,
    required this.businessId,
    required this.key,
  });
  final String serverUrl;
  final String businessId;
  final String key;

  Map<String, Object?> toJson() => {'url': serverUrl, 'key': key};
}

class SyncException implements Exception {
  const SyncException(this.message);

  /// پیام فارسی قابل نمایش به کاربر.
  final String message;
  @override
  String toString() => message;
}

/// یک تغییر: ردیف کامل یک جدول.
class SyncChange {
  const SyncChange({
    required this.table,
    required this.id,
    required this.data,
    this.seq = 0,
    this.deviceId = '',
  });
  final String table;
  final String id;
  final Map<String, Object?> data;
  final int seq;
  final String deviceId;
}

class PullPage {
  const PullPage(this.changes, this.next, this.more);
  final List<SyncChange> changes;
  final int next;
  final bool more;
}

abstract class SyncTransport {
  Future<void> register(String deviceId, {String? name});
  Future<void> push(String deviceId, String batchId, List<SyncChange> changes);
  Future<PullPage> pull(int after, {int limit});
}

class HttpSyncTransport implements SyncTransport {
  HttpSyncTransport(this.config, {http.Client? client, this.signupToken})
    : _client = client ?? http.Client();
  final SyncConfig config;
  final String? signupToken;
  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = config.serverUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/v1/businesses/${config.businessId}$path')
        .replace(queryParameters: query);
  }

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${config.key}',
    'Content-Type': 'application/json; charset=utf-8',
    'X-Signup-Token': ?signupToken,
  };

  Future<Map<String, Object?>> _send(
    Future<http.Response> Function() request,
  ) async {
    final http.Response r;
    try {
      r = await request().timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const SyncException('سرور جواب نداد. اینترنت را نگاه کن.');
    } on Exception {
      throw const SyncException(
        'به سرور وصل نشد. اینترنت یا نشانی سرور را نگاه کن.',
      );
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      body = null;
    }
    if (r.statusCode == 200 && body is Map) return body.cast<String, Object?>();
    final detail = body is Map && body['detail'] is String
        ? body['detail'] as String
        : 'سرور خطا داد (${r.statusCode}).';
    throw SyncException(detail);
  }

  @override
  Future<void> register(String deviceId, {String? name}) => _send(
    () => _client.post(
      _uri('/devices'),
      headers: _headers,
      body: jsonEncode({'device_id': deviceId, 'name': ?name}),
    ),
  );

  @override
  Future<void> push(
    String deviceId,
    String batchId,
    List<SyncChange> changes,
  ) => _send(
    () => _client.post(
      _uri('/push'),
      headers: _headers,
      body: jsonEncode({
        'device_id': deviceId,
        'batch_id': batchId,
        'changes': [
          for (final c in changes)
            {'table': c.table, 'id': c.id, 'data': c.data},
        ],
      }),
    ),
  );

  @override
  Future<PullPage> pull(int after, {int limit = 1000}) async {
    final j = await _send(
      () => _client.get(
        _uri('/pull', {'after': '$after', 'limit': '$limit'}),
        headers: _headers,
      ),
    );
    return PullPage(
      [
        for (final c in (j['changes']! as List).cast<Map>())
          SyncChange(
            seq: c['seq'] as int,
            deviceId: c['device_id'] as String,
            table: c['table'] as String,
            id: c['id'] as String,
            data: (c['data'] as Map).cast<String, Object?>(),
          ),
      ],
      j['next']! as int,
      j['more']! as bool,
    );
  }
}
