import 'package:flutter/services.dart';

/// Stable app-facing boundary. A partner-specific native SDK is connected
/// behind this channel after the financial institution is selected.
class TapToPayBridge {
  static const _channel = MethodChannel('ng.tapdesk/payment_acceptance');

  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// [clientSession] is an opaque partner-issued session. Never pass PAN,
  /// PIN, CVV, raw NFC data, or cardholder credentials through this bridge.
  Future<Map<String, dynamic>> startPayment({
    required String paymentId,
    required int amountKobo,
    required String currency,
    required Map<String, dynamic> clientSession,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'startPayment',
        {
          'paymentId': paymentId,
          'amountKobo': amountKobo,
          'currency': currency,
          'clientSession': clientSession,
        },
      );
      return result ?? const {'result': 'unknown'};
    } on MissingPluginException {
      return const {'result': 'unavailable'};
    } on PlatformException catch (error) {
      return {'result': 'error', 'code': error.code};
    }
  }
}
