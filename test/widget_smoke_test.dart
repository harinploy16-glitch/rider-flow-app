import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_flow/controllers/rider_providers.dart';
import 'package:rider_flow/data/repositories/rider_repository.dart';
import 'package:rider_flow/data/repositories/settings_repository.dart';
import 'package:rider_flow/main.dart';
import 'package:rider_flow/models/delivery_round.dart';
import 'package:rider_flow/models/delivery_stop.dart';
import 'package:rider_flow/models/rider_settings.dart';
import 'package:rider_flow/models/saved_customer.dart';

class _FakeRiderRepository extends RiderRepository {
  List<DeliveryStop> _active = [];
  List<DeliveryRound> _history = [];
  final List<SavedCustomer> _customers = [];

  @override
  Future<List<DeliveryStop>> loadActiveStops() async => _active;

  @override
  Future<void> saveActiveStops(List<DeliveryStop> stops) async {
    _active = List<DeliveryStop>.from(stops);
  }

  @override
  Future<List<DeliveryRound>> loadHistoryRounds() async => _history;

  @override
  Future<void> archiveRound(DeliveryRound round) async {
    _history.insert(0, round);
    _active = [];
  }

  @override
  Future<List<SavedCustomer>> loadSavedCustomers() async => _customers;

  @override
  Future<void> upsertCustomerFromStop(DeliveryStop stop) async {}

  @override
  Future<void> deleteRound(String roundId) async {
    _history.removeWhere((r) => r.id == roundId);
  }

  @override
  Future<void> clearAllHistory() async {
    _history = [];
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  RiderSettings _settings = const RiderSettings();

  @override
  Future<RiderSettings> load() async => _settings;

  @override
  Future<void> save(RiderSettings settings) async {
    _settings = settings;
  }
}

void main() {
  testWidgets('RiderFlowApp renders navigation tabs cleanly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          riderRepositoryProvider.overrideWithValue(_FakeRiderRepository()),
          settingsRepositoryProvider.overrideWithValue(_FakeSettingsRepository()),
        ],
        child: const RiderFlowApp(enableDeviceHooks: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('แผนที่ & วิ่งงาน'), findsOneWidget);
    expect(find.text('รับงานชุด'), findsOneWidget);
    expect(find.text('บัญชี & ประวัติ'), findsOneWidget);
    expect(find.text('ตั้งค่า'), findsOneWidget);

    await tester.tap(find.text('รับงานชุด'));
    await tester.pumpAndSettle();
    expect(find.text('รับงานชุด & ลูกค้าประจำ'), findsOneWidget);

    await tester.tap(find.text('บัญชี & ประวัติ'));
    await tester.pumpAndSettle();
    expect(find.text('บัญชี & ประวัติรอบวิ่ง'), findsOneWidget);

    await tester.tap(find.text('ตั้งค่า'));
    await tester.pumpAndSettle();
    expect(find.text('ตั้งค่า RiderFlow'), findsOneWidget);
  });
}
