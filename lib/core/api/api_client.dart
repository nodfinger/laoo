import '../network/http_service.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

class ApiClient implements JsonApiClient {
  ApiClient({HttpService? httpService}) : _http = httpService ?? HttpService();

  final HttpService _http;

  Stream<String> notificationStream() => _http.notificationStream();

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) {
    return _http.get(path, query: query, authenticated: authenticated);
  }

  Future<List<int>> getBytes(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) => _http.getBytes(path, query: query, authenticated: authenticated);

  @override
  Future<dynamic> post(String path, {Object? body, bool authenticated = true, Duration? timeout}) {
    return _http.post(path, body: body, authenticated: authenticated, timeout: timeout);
  }

  @override
  Future<dynamic> put(String path, {Object? body, bool authenticated = true}) {
    return _http.put(path, body: body, authenticated: authenticated);
  }

  Future<dynamic> patch(
    String path, {
    Object? body,
    bool authenticated = true,
  }) {
    return _http.patch(path, body: body, authenticated: authenticated);
  }

  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) {
    return _http.delete(
      path,
      body: body,
      query: query,
      authenticated: authenticated,
    );
  }

  Future<dynamic> upload(
    String path, {
    String? fileName,
    String? filename,
    required List<int> bytes,
    Map<String, String>? fields,
    bool authenticated = true,
    Duration? timeout,
  }) {
    final resolvedFileName = fileName ?? filename;
    if (resolvedFileName == null || resolvedFileName.isEmpty) {
      throw ArgumentError('fileName is required');
    }
    return _http.upload(
      path,
      fileName: resolvedFileName,
      bytes: bytes,
      fields: fields,
      authenticated: authenticated,
      timeout: timeout,
    );
  }

  void dispose() => _http.dispose();
}
