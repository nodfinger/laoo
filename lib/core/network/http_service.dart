import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_exception.dart';
import '../auth/auth_storage.dart';
import '../config/api_config.dart';

class HttpService {
  HttpService({http.Client? client, AuthStorage? authStorage})
    : _client = client ?? http.Client(),
      _authStorage = authStorage ?? AuthStorage();

  final http.Client _client;
  final AuthStorage _authStorage;

  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final uri = _buildUri(path, query);

    final response = await _client
        .get(uri, headers: await _headers(authenticated: authenticated))
        .timeout(ApiConfig.requestTimeout);

    return _decode(response);
  }

  Stream<String> notificationStream() async* {
    final request = http.Request('GET', _buildUri('/api/notifications/stream'));
    request.headers.addAll(await _headers(authenticated: true));
    request.headers['Accept'] = 'text/event-stream';
    final response = await _client.send(request).timeout(ApiConfig.requestTimeout);
    if (response.statusCode != 200) {
      await response.stream.drain<void>();
      throw ApiException(statusCode: response.statusCode, message: 'ไม่สามารถเชื่อมต่อการแจ้งเตือนได้');
    }
    await for (final line in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.startsWith('data: ')) yield line.substring(6);
    }
  }

  Future<List<int>> getBytes(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final response = await _client
        .get(
          _buildUri(path, query),
          headers: await _headers(authenticated: authenticated),
        )
        .timeout(ApiConfig.requestTimeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    _decode(response);
    throw StateError('ไม่สามารถอ่านไฟล์ได้');
  }

  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
    Duration? timeout,
  }) async {
    final uri = _buildUri(path);

    final response = await _client
        .post(
          uri,
          headers: await _headers(authenticated: authenticated),
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(timeout ?? ApiConfig.requestTimeout);

    return _decode(response);
  }

  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    final uri = _buildUri(path);

    final response = await _client
        .put(
          uri,
          headers: await _headers(authenticated: authenticated),
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(ApiConfig.requestTimeout);

    return _decode(response);
  }

  Future<dynamic> patch(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    final uri = _buildUri(path);
    final response = await _client
        .patch(
          uri,
          headers: await _headers(authenticated: authenticated),
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(ApiConfig.requestTimeout);
    return _decode(response);
  }

  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final uri = _buildUri(path, query);

    final response = await _client
        .delete(
          uri,
          headers: await _headers(authenticated: authenticated),
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(ApiConfig.requestTimeout);

    return _decode(response);
  }

  Future<dynamic> upload(
    String path, {
    required String fileName,
    required List<int> bytes,
    Map<String, String>? fields,
    bool authenticated = true,
    Duration? timeout,
  }) async {
    final request = http.MultipartRequest('POST', _buildUri(path));
    request.headers.addAll(await _headers(authenticated: authenticated));
    if (fields != null) request.fields.addAll(fields);
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: fileName),
    );
    final response = await request.send().timeout(timeout ?? ApiConfig.requestTimeout);
    return _decode(await http.Response.fromStream(response));
  }

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(ApiConfig.baseUrl);
    final uri = base.resolve(path);

    if (query == null || query.isEmpty) {
      return uri;
    }

    return uri.replace(queryParameters: query);
  }

  Future<Map<String, String>> _headers({required bool authenticated}) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };

    if (authenticated) {
      final token = await _authStorage.readAccessToken();

      if (token == null || token.isEmpty) {
        throw const ApiException(
          statusCode: 401,
          message: 'ไม่พบ Access Token กรุณาเข้าสู่ระบบใหม่',
        );
      }

      headers['Authorization'] = 'Bearer $token';
    }

    return headers;
  }

  dynamic _decode(http.Response response) {
    final text = utf8.decode(response.bodyBytes);

    dynamic data;
    if (text.trim().isNotEmpty) {
      try {
        data = jsonDecode(text);
      } catch (_) {
        data = text;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return data;
    }

    String message = 'เกิดข้อผิดพลาดในการเรียก API';
    final descriptions = <String>[];

    if (data is Map<String, dynamic>) {
      message =
          data['message']?.toString() ?? data['title']?.toString() ?? message;
      final description =
          data['description']?.toString() ?? data['detail']?.toString();
      if (description != null && description.trim().isNotEmpty) {
        descriptions.add(description.trim());
      }
      final errors = data['errors'];
      if (errors is Map) {
        final validationDetails = errors.entries
            .map((entry) {
              final value = entry.value is List
                  ? (entry.value as List).join(', ')
                  : entry.value.toString();
              return '${entry.key}: $value';
            })
            .where((value) => value.trim().isNotEmpty)
            .join('\n');
        if (validationDetails.isNotEmpty) {
          descriptions.add(validationDetails);
        }
      }
    } else if (data is String && data.trim().isNotEmpty) {
      message = data;
    }

    if (descriptions.isEmpty) {
      descriptions.add(_fallbackErrorDescription(response.statusCode));
    }
    message =
        '$message\nรายละเอียดเพิ่มเติม: ${descriptions.toSet().join('\n')}';

    throw ApiException(
      statusCode: response.statusCode,
      message: message,
      details: data,
    );
  }

  String _fallbackErrorDescription(int statusCode) => switch (statusCode) {
    401 => 'Session หมดอายุหรือยังไม่ได้เข้าสู่ระบบ กรุณาเข้าสู่ระบบใหม่',
    403 =>
      'บัญชีนี้ไม่มีสิทธิ์ดำเนินการ กรุณาติดต่อผู้ดูแลระบบเพื่อตรวจสอบสิทธิ์',
    404 => 'ไม่พบข้อมูลหรือบริการที่ร้องขอ กรุณาตรวจสอบรายการแล้วลองใหม่',
    408 || 504 => 'ระบบใช้เวลาตอบสนองนานเกินไป กรุณาลองใหม่อีกครั้ง',
    409 =>
      'ข้อมูลมีการเปลี่ยนแปลงหรือกำลังถูกใช้งาน กรุณาโหลดข้อมูลใหม่แล้วลองอีกครั้ง',
    422 => 'ข้อมูลบางรายการไม่ถูกต้อง กรุณาตรวจสอบข้อมูลที่กรอกแล้วลองใหม่',
    >= 500 =>
      'ระบบฝั่งเซิร์ฟเวอร์ขัดข้อง กรุณาลองใหม่อีกครั้งหรือติดต่อผู้ดูแลระบบ',
    _ =>
      'ไม่สามารถดำเนินการได้ กรุณาลองใหม่อีกครั้ง หากยังพบปัญหาให้ติดต่อผู้ดูแลระบบ',
  };

  void dispose() {
    _client.close();
  }
}
