import 'package:flutter_test/flutter_test.dart';
import 'package:rider_flow/services/intake/plus_code_decoder.dart';

void main() {
  group('PlusCodeDecoder', () {
    test('round-trips full Plus Code coordinates in Bangkok', () {
      const lat = 13.756331;
      const lng = 100.501765;
      final code = PlusCodeDecoder.encode(lat, lng, codeLength: 10);
      expect(PlusCodeDecoder.isFull(code), isTrue);

      final decoded = PlusCodeDecoder.decode(code);
      expect(decoded, isNotNull);
      expect((decoded!.latitude - lat).abs(), lessThan(0.001));
      expect((decoded.longitude - lng).abs(), lessThan(0.001));
    });

    test('recovers short Plus Code relative to Bangkok reference', () {
      const lat = 13.756331;
      const lng = 100.501765;
      final full = PlusCodeDecoder.encode(lat, lng, codeLength: 10);
      final shortCode = full.substring(4); // e.g. QG42+GP
      expect(PlusCodeDecoder.isShort(shortCode), isTrue);

      final decoded = PlusCodeDecoder.decode(
        shortCode,
        referenceLat: 13.75,
        referenceLng: 100.50,
      );
      expect(decoded, isNotNull);
      expect((decoded!.latitude - lat).abs(), lessThan(0.001));
      expect((decoded.longitude - lng).abs(), lessThan(0.001));
    });

    test('extracts Plus Code and locality hint from Thai message', () {
      final res = PlusCodeDecoder.extractCandidate(
        'ส่งคุณสมชาย QG42+GP กรุงเทพมหานคร 0812345678',
      );
      expect(res, isNotNull);
      expect(res!.$1, 'QG42+GP');
      expect(res.$2, contains('กรุงเทพมหานคร'));
    });
  });
}
