import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:4100',
);

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class TapDeskApi {
  TapDeskApi({http.Client? client, FlutterSecureStorage? storage})
      : _client = client ?? http.Client(),
        _storage = storage ?? const FlutterSecureStorage();

  final http.Client _client;
  final FlutterSecureStorage _storage;
  static const _tokenKey = 'tapdesk_access_token';
  static const _pendingPaymentKey = 'tapdesk_pending_payment';

  Future<String?> get token => _storage.read(key: _tokenKey);

  Future<Map<String, dynamic>> register({
    required String businessName,
    required String fullName,
    required String email,
    required String password,
  }) => _auth('/v1/auth/register', {
        'businessName': businessName,
        'fullName': fullName,
        'email': email,
        'password': password,
      });

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) => _auth('/v1/auth/login', {'email': email, 'password': password});

  Future<Map<String, dynamic>> _auth(
    String path,
    Map<String, Object?> payload,
  ) async {
    final result = await _request('POST', path, body: payload, authenticated: false);
    await _storage.write(key: _tokenKey, value: result['token'] as String);
    return result;
  }

  Future<Map<String, dynamic>> me() => _request('GET', '/v1/me');

  Future<List<Map<String, dynamic>>> payments({int limit = 50}) async {
    final result = await _request('GET', '/v1/payments?limit=$limit');
    return _items(result);
  }

  Future<List<Map<String, dynamic>>> payouts({int limit = 20}) async {
    final result = await _request('GET', '/v1/payouts?limit=$limit');
    return _items(result);
  }

  Future<List<Map<String, dynamic>>> refunds({int limit = 20}) async {
    final result = await _request('GET', '/v1/refunds?limit=$limit');
    return _items(result);
  }

  Future<Map<String, dynamic>> createPayment({
    required int amountKobo,
    required String idempotencyKey,
  }) => _request('POST', '/v1/payments', body: {
        'amountKobo': amountKobo,
        'idempotencyKey': idempotencyKey,
      });

  Future<Map<String, dynamic>> refund({
    required String paymentId,
    required String idempotencyKey,
  }) => _request('POST', '/v1/payments/$paymentId/refunds', body: {
        'idempotencyKey': idempotencyKey,
        'reason': 'Merchant requested refund',
      });

  Future<Map<String, dynamic>> payment(String id) =>
      _request('GET', '/v1/payments/$id');

  Future<void> clearSession() => _storage.delete(key: _tokenKey);

  Future<void> savePendingPayment({required String idempotencyKey, required int amountKobo}) =>
      _storage.write(key: _pendingPaymentKey, value: jsonEncode({'idempotencyKey': idempotencyKey, 'amountKobo': amountKobo}));

  Future<Map<String, dynamic>?> pendingPayment() async {
    final value = await _storage.read(key: _pendingPaymentKey);
    if (value == null) return null;
    try { return jsonDecode(value) as Map<String, dynamic>; } catch (_) { await clearPendingPayment(); return null; }
  }

  Future<void> clearPendingPayment() => _storage.delete(key: _pendingPaymentKey);

  List<Map<String, dynamic>> _items(Map<String, dynamic> response) =>
      (response['items'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool authenticated = true,
  }) async {
    final uri = Uri.parse('$apiBaseUrl$path');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (authenticated) {
      final value = await token;
      if (value != null) headers['Authorization'] = 'Bearer $value';
    }
    late http.Response response;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(const Duration(seconds: 20));
      response = await http.Response.fromStream(streamed);
    } on Exception catch (error) {
      throw ApiException('Could not reach the server. Check your connection and try again. ($error)');
    }
    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(decoded['error'] as String? ?? 'Request failed',
          statusCode: response.statusCode);
    }
    return decoded;
  }
}
