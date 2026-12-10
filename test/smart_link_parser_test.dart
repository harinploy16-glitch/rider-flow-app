import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:rider_flow/models/delivery_stop.dart';
import 'package:rider_flow/models/saved_customer.dart';
import 'package:rider_flow/services/intake/smart_link_parser.dart';

void main() {
  group('SmartLinkParser', () {
    test('keeps single multi-line customer as 1 block and splits blank-line multi-customers', () {
      const single = 'คุณสมชาย\n081-234-5678\nCOD 350 บาท\nhttps://maps.google.com/?q=13.75,100.50';
      expect(SmartLinkParser.splitMultiCustomerBlocks(single).length, 1);

      const multi = '''
คุณสมชาย
081-234-5678
COD 350 บาท
https://maps.google.com/?q=13.75,100.50

คุณสมหญิง
089-999-8888
https://maps.google.com/?q=13.76,100.51
''';
      final blocks = SmartLinkParser.splitMultiCustomerBlocks(multi);
      expect(blocks.length, 2);
    });

    test('splits numbered customer list cleanly', () {
      const numbered = '''
1. พี่เอ 0811112222 13.7510, 100.5010 COD 250 บาท
2. พี่บี 0823334444 13.7610, 100.5110
''';
      final blocks = SmartLinkParser.splitMultiCustomerBlocks(numbered);
      expect(blocks.length, 2);
    });

    test('extracts clean Thai customer info without leaking COD or phone into name', () {
      const raw = 'คุณก้องเกียรติ +66 81-234-5678 เก็บปลายทาง 490 บาท 2 กล่อง ด่วน แช่เย็น รหัส TH12345678 https://www.facebook.com/l.php?u=https%3A%2F%2Fwww.google.com%2Fmaps%2Fplace%2FSiam%2F%4013.7465%2C100.5347%2C17z%2Fdata%3D!3m1!4b1!3d13.7465!4d100.5347';
      final parsed = SmartLinkParser.parseOffline(raw);

      expect(parsed.phone, '0812345678');
      expect(parsed.codAmount, 490);
      expect(parsed.parcelCount, 2);
      expect(parsed.parcelCode, 'TH12345678');
      expect(parsed.priority, StopPriority.urgent);
      expect(parsed.parcelTags, contains('แช่เย็น'));
      expect(parsed.point, isNotNull);
      expect(parsed.point!.latitude, closeTo(13.7465, 0.0001));
      expect(parsed.name, 'คุณก้องเกียรติ');
      expect(parsed.name, isNot(contains('490')));
    });

    test('auto-matches saved customer by phone when link is missing', () {
      final book = [
        SavedCustomer(
          phone: '0891112222',
          customerName: 'ร้านเจ๊พร',
          address: 'ตลาดบางแค',
          lat: 13.7111,
          lng: 100.4089,
          defaultNote: 'ส่งหลังร้าน',
        ),
      ];

      final parsed = SmartLinkParser.parseOffline(
        '089-111-2222 COD 180 บาท',
        customerBook: book,
      );
      expect(parsed.matchedFromCustomerBook, isTrue);
      expect(parsed.point, isNotNull);
      expect(parsed.point!.latitude, closeTo(13.7111, 0.0001));
      expect(parsed.note, 'ส่งหลังร้าน');
      expect(parsed.codAmount, 180);
    });

    test('detects duplicate stop by phone or proximity < 35m', () {
      final existing = [
        DeliveryStop(
          id: '1',
          customerName: 'สมชาย',
          phone: '0812345678',
          address: 'สุขุมวิท',
          lat: 13.7500,
          lng: 100.5000,
        ),
      ];

      final byPhone = SmartLinkParser.findDuplicateStop(
        existingStops: existing,
        phone: '+66 81-234-5678',
        point: const LatLng(13.8000, 100.6000),
      );
      expect(byPhone, isNotNull);

      final byDistance = SmartLinkParser.findDuplicateStop(
        existingStops: existing,
        phone: '0999999999',
        point: const LatLng(13.7501, 100.5001),
      );
      expect(byDistance, isNotNull);
    });
  });
}
