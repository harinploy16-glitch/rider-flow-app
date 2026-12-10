import 'package:flutter/services.dart';

/// Receives incoming shared text / Google Maps / geo: links from Android MainActivity.
class IntentBridge {
  static const _channel = MethodChannel('rider_flow/intent');

  static void listen(void Function(String incomingText) onIncoming) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingLink') {
        final text = (call.arguments as String? ?? '').trim();
        if (text.isNotEmpty) {
          onIncoming(text);
        }
      }
    });

    _channel.invokeMethod<String>('getInitialLink').then((text) {
      final cleaned = (text ?? '').trim();
      if (cleaned.isNotEmpty) {
        onIncoming(cleaned);
      }
    }).catchError((_) {});
  }
}
