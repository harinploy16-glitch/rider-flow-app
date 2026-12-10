import 'package:flutter_tts/flutter_tts.dart';
import '../../core/utils/formatters.dart';
import '../../models/delivery_stop.dart';

class RiderTtsService {
  RiderTtsService._();

  static final FlutterTts _tts = FlutterTts();
  static bool _initialized = false;

  static Future<void> _ensureInit() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.setLanguage('th-TH');
      await _tts.setSpeechRate(0.52);
      await _tts.setPitch(1.0);
    } catch (_) {}
  }

  static Future<void> speak(String message) async {
    try {
      await _ensureInit();
      await _tts.stop();
      await _tts.speak(message);
    } catch (_) {}
  }

  static Future<void> announceNextStop(DeliveryStop stop, int number) async {
    final codText = stop.codAmount > 0
        ? ' เก็บปลายทาง ${Formatters.money(stop.codAmount)} บาท'
        : ' ไม่มียอดเก็บเงิน';
    await speak('จุดที่ $number คุณ${stop.displayTitle}$codText');
  }

  static Future<void> announceArrival(DeliveryStop stop) async {
    final codText = stop.codAmount > 0
        ? ' เตรียมเก็บยอด ${Formatters.money(stop.codAmount)} บาท'
        : '';
    await speak('ใกล้ถึงจุดส่ง คุณ${stop.displayTitle} แล้วครับ$codText');
  }

  static Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
