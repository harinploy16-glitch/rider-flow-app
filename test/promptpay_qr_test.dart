import 'package:flutter_test/flutter_test.dart';
import 'package:rider_flow/services/payment/promptpay_qr_service.dart';

void main() {
  group('PromptPayQrService', () {
    test('sanitizes mobile, national ID, and invalid targets', () {
      expect(PromptPayQrService.sanitizeTarget('081-234-5678'), '0066812345678');
      expect(PromptPayQrService.sanitizeTarget('1234567890123'), '1234567890123');
      expect(PromptPayQrService.sanitizeTarget('12345'), isNull);
    });

    test('builds valid EMVCo PromptPay payload with amount and CRC16', () {
      final payload = PromptPayQrService.buildPayload(
        target: '0812345678',
        amount: 350.50,
      );
      expect(payload, isNotNull);
      expect(payload!, startsWith('000201'));
      expect(payload, contains('29370016A00000067701011101130066812345678'));
      expect(payload, contains('5303764'));
      expect(payload, contains('5406350.50'));
      expect(payload, contains('5802TH'));

      // Verify trailing 4 hex chars match CRC16-CCITT over body + "6304"
      final body = payload.substring(0, payload.length - 4);
      final crc = payload.substring(payload.length - 4);
      expect(crc, PromptPayQrService.crc16Ccitt(body));

      // Verify 13-digit National ID uses sub-tag 02 and 15-digit e-wallet uses 03
      final nidPayload = PromptPayQrService.buildPayload(target: '1100500123456');
      expect(nidPayload, contains('29370016A00000067701011102131100500123456'));
      final ewalletPayload =
          PromptPayQrService.buildPayload(target: '140000123456789');
      expect(ewalletPayload, contains('29390016A0000006770101110315140000123456789'));
    });
  });
}
