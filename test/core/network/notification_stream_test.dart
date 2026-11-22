import 'dart:convert';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:laoo/core/api/api_exception.dart';
import 'package:laoo/core/auth/auth_storage.dart';
import 'package:laoo/core/network/http_service.dart';

class _Storage extends Fake implements AuthStorage {
  @override
  Future<String?> readAccessToken() async => 'test-token';
}

class _Client extends http.BaseClient {
  _Client(this.status);
  final int status;
  http.BaseRequest? request;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest value) async {
    request = value;
    return http.StreamedResponse(Stream.value(utf8.encode(': keepalive\n\ndata: {"items":[]}\n\n')), status);
  }
}

class _StreamingClient extends http.BaseClient {
  final chunks=StreamController<List<int>>();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest value) async => http.StreamedResponse(chunks.stream,200);
}

void main() {
  test('stream uses authorization header and emits data events', () async {
    final client = _Client(200);
    final service = HttpService(client: client, authStorage: _Storage());
    expect(await service.notificationStream().toList(), ['{"items":[]}']);
    expect(client.request!.headers['Authorization'], 'Bearer test-token');
    expect(client.request!.url.query, isEmpty);
    service.dispose();
  });
  test('stream rejects forbidden response', () async {
    final service = HttpService(client: _Client(403), authStorage: _Storage());
    await expectLater(service.notificationStream(), emitsError(isA<ApiException>()));
    service.dispose();
  });
  test('event arrives before connection closes, even when chunks split', () async {
    final client=_StreamingClient();
    final service=HttpService(client:client,authStorage:_Storage());
    final received=Completer<String>();
    final subscription=service.notificationStream().listen(received.complete);
    client.chunks.add(utf8.encode('data: {"items":'));
    client.chunks.add(utf8.encode('[]}\n\n'));
    expect(await received.future.timeout(const Duration(seconds:2)), '{"items":[]}');
    await subscription.cancel();
    await client.chunks.close();
    service.dispose();
  });
}
