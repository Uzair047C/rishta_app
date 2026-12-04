import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:rishta/core/api.dart';
import 'package:rishta/core/auth_storage.dart';

// The two non-trivial branches of the Api request path:
// 1. idempotency key is generated once per logical action and REUSED on the
//    401-refresh retry (not regenerated — otherwise the backend dedupes nothing).
// 2. a hard refresh failure clears storage and fires onSessionExpired exactly
//    once; a network failure during refresh does neither.
class _StubAuthStorage implements AuthStorage {
  _StubAuthStorage({this.refreshToken});
  String? refreshToken;
  String? accessToken = 'expired-token';
  bool cleared = false;

  @override
  Future<void> clear() async => cleared = true;

  @override
  Future<String?> getAccessToken() async => accessToken;

  @override
  Future<String?> getRefreshToken() async => refreshToken;

  @override
  Future<String?> getUserId() async => 'u1';

  @override
  Future<bool> hasSession() async => accessToken != null && refreshToken != null;

  @override
  Future<void> setAccessToken(String accessToken) async => this.accessToken = accessToken;

  @override
  Future<void> setTokens({required String accessToken, required String refreshToken, required String userId}) async {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }
}

void main() {
  test('idempotency key is reused across the 401 refresh retry', () async {
    final keys = <String>[];
    final storage = _StubAuthStorage(refreshToken: 'r1');
    final client = MockClient((req) async {
      // Record the key on every like request, including the one that 401s.
      if (req.url.path == '/feed/like') keys.add(req.headers['idempotency-key'] ?? '');
      final auth = req.headers['authorization'] ?? '';
      if (auth.endsWith('expired-token')) {
        return http.Response(jsonEncode({'message': 'Unauthorized'}), 401);
      }
      if (req.url.path == '/auth/refresh') {
        return http.Response(
            jsonEncode({'accessToken': 'good-token', 'refreshToken': 'r2'}), 200);
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final api = Api(client: client, baseUrl: 'https://test.local', authStorage: storage);
    final result = await api.post<Map<String, dynamic>>('/feed/like', body: {'userId': 'x'},
        parse: (j) => j as Map<String, dynamic>);

    expect(result['ok'], isTrue);
    expect(keys.length, 2, reason: 'one original request + one retry');
    expect(keys[0], isNotEmpty);
    expect(keys[0], keys[1], reason: 'retry must reuse the same key');
    // Key is cleared after the action completes; the next action gets a new one.
    expect(storage.accessToken, 'good-token');
  });

  test('hard refresh failure clears storage and notifies session expiry once', () async {
    var expired = 0;
    final storage = _StubAuthStorage(refreshToken: 'r1');
    final client = MockClient((req) async {
      if (req.url.path == '/auth/refresh') {
        return http.Response(jsonEncode({'message': 'Unauthorized'}), 401);
      }
      return http.Response(jsonEncode({'message': 'Unauthorized'}), 401);
    });

    final api = Api(
      client: client,
      baseUrl: 'https://test.local',
      authStorage: storage,
      onSessionExpired: () => expired++,
    );
    await expectLater(
      api.get<String>('/profile', (j) => j.toString()),
      throwsA(isA<ApiException>()),
    );

    expect(storage.cleared, isTrue);
    expect(expired, 1);

    // A second failing request after expiry does not re-fire the callback.
    await expectLater(
      api.get<String>('/profile', (j) => j.toString()),
      throwsA(isA<ApiException>()),
    );
    expect(expired, 1);
  });
}
