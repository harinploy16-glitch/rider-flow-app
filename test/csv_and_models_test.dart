import 'package:flutter_test/flutter_test.dart';
import 'package:rider_flow/models/delivery_round.dart';
import 'package:rider_flow/models/delivery_stop.dart';
import 'package:rider_flow/services/intake/csv_service.dart';

void main() {
  group('CsvService & DeliveryRound ledger', () {
    test('exports and re-imports CSV with Thai fields and commas safely', () {
      final round = DeliveryRound(
        id: 'rd1',
        startedAt: DateTime(2026, 12, 10, 9, 0),
        finishedAt: DateTime(2026, 12, 10, 17, 0),
        fuelCost: 120,
        extraExpense: 30,
        stops: [
          DeliveryStop(
            id: 's1',
            customerName: 'คุณสมชาย',
            phone: '0812345678',
            address: '99/1 ถ.สุขุมวิท, แขวงพระโขนง',
            lat: 13.7055,
            lng: 100.5998,
            codAmount: 350,
            codCollected: 350,
            paymentMethod: PaymentMethod.cash,
            status: StopStatus.delivered,
            parcelCode: 'TH111222',
            note: 'ฝากป้อมยาม',
          ),
          DeliveryStop(
            id: 's2',
            customerName: 'คุณนุ่น',
            phone: '0898887777',
            address: 'สยามสแควร์',
            lat: 13.7456,
            lng: 100.5341,
            codAmount: 500,
            codCollected: 500,
            paymentMethod: PaymentMethod.transfer,
            status: StopStatus.delivered,
            parcelCode: 'TH333444',
          ),
        ],
      );

      expect(round.cashCollected, 350);
      expect(round.transferCollected, 500);
      expect(round.totalCodCollected, 850);
      expect(round.totalExpenses, 150);
      expect(round.netCashOnHand, 200);

      final csv = CsvService.exportRoundToCsv(round);
      final parsed = CsvService.parseStopsFromCsv(csv);
      expect(parsed.length, 2);
      expect(parsed[0].customerName, 'คุณสมชาย');
      expect(parsed[0].address, '99/1 ถ.สุขุมวิท, แขวงพระโขนง');
      expect(parsed[0].codAmount, 350);
      expect(parsed[0].parcelCode, 'TH111222');
    });
  });
}
