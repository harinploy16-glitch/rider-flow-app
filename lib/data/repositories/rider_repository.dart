import 'package:sqflite/sqflite.dart';
import '../../core/utils/formatters.dart';
import '../../models/delivery_round.dart';
import '../../models/delivery_stop.dart';
import '../../models/rider_settings.dart';
import '../../models/saved_customer.dart';
import '../database/app_database.dart';

class RiderRepository {
  RiderRepository({Future<Database> Function()? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  final Future<Database> Function() _dbProvider;

  Future<List<DeliveryStop>> loadActiveStops() async {
    final db = await _dbProvider();
    final rows = await db.query(
      'stops',
      where: 'round_id = ?',
      whereArgs: ['active'],
      orderBy: 'sort_order ASC, created_at ASC',
    );
    return rows.map(DeliveryStop.fromDbMap).toList();
  }

  Future<void> saveActiveStops(List<DeliveryStop> stops) async {
    final db = await _dbProvider();
    await db.transaction((txn) async {
      await txn.delete('stops', where: 'round_id = ?', whereArgs: ['active']);
      final batch = txn.batch();
      for (var i = 0; i < stops.length; i++) {
        final normalized = stops[i].copyWith(roundId: 'active', sortOrder: i);
        batch.insert(
          'stops',
          normalized.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<DeliveryRound>> loadHistoryRounds() async {
    final db = await _dbProvider();
    final roundRows = await db.query(
      'rounds',
      orderBy: 'finished_at DESC',
    );
    final result = <DeliveryRound>[];
    for (final r in roundRows) {
      final roundId = r['id'] as String;
      final stopRows = await db.query(
        'stops',
        where: 'round_id = ?',
        whereArgs: [roundId],
        orderBy: 'sort_order ASC',
      );
      result.add(
        DeliveryRound.fromDbMap(
          r,
          stops: stopRows.map(DeliveryStop.fromDbMap).toList(),
        ),
      );
    }
    return result;
  }

  Future<void> archiveRound(DeliveryRound round) async {
    final db = await _dbProvider();
    await db.transaction((txn) async {
      await txn.insert(
        'rounds',
        round.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete('stops', where: 'round_id = ?', whereArgs: ['active']);
      final batch = txn.batch();
      for (var i = 0; i < round.stops.length; i++) {
        final archivedStop =
            round.stops[i].copyWith(roundId: round.id, sortOrder: i);
        batch.insert(
          'stops',
          archivedStop.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> updateRoundExpenses({
    required String roundId,
    required double fuelCost,
    required double extraExpense,
    required String notes,
  }) async {
    final db = await _dbProvider();
    await db.update(
      'rounds',
      {
        'fuel_cost': fuelCost,
        'extra_expense': extraExpense,
        'notes': notes,
      },
      where: 'id = ?',
      whereArgs: [roundId],
    );
  }

  Future<void> deleteRound(String roundId) async {
    final db = await _dbProvider();
    await db.transaction((txn) async {
      await txn.delete('stops', where: 'round_id = ?', whereArgs: [roundId]);
      await txn.delete('rounds', where: 'id = ?', whereArgs: [roundId]);
    });
  }

  Future<void> clearAllHistory() async {
    final db = await _dbProvider();
    await db.transaction((txn) async {
      await txn.delete('stops', where: 'round_id != ?', whereArgs: ['active']);
      await txn.delete('rounds');
    });
  }

  Future<List<SavedCustomer>> loadSavedCustomers() async {
    final db = await _dbProvider();
    final rows = await db.query(
      'saved_customers',
      orderBy: 'last_delivered_at DESC',
    );
    return rows.map(SavedCustomer.fromDbMap).toList();
  }

  Future<void> upsertCustomerFromStop(DeliveryStop stop) async {
    final normalizedPhone = Formatters.normalizePhone(stop.phone);
    if (normalizedPhone.length < 9 || stop.point == null) return;

    final db = await _dbProvider();
    final existing = await db.query(
      'saved_customers',
      where: 'phone = ?',
      whereArgs: [normalizedPhone],
      limit: 1,
    );
    final prevCount = existing.isNotEmpty
        ? ((existing.first['delivery_count'] as num?)?.toInt() ?? 0)
        : 0;

    final record = SavedCustomer(
      phone: normalizedPhone,
      customerName: stop.customerName.trim().isNotEmpty
          ? stop.customerName.trim()
          : (existing.isNotEmpty
              ? (existing.first['customer_name'] as String? ?? '')
              : ''),
      address: stop.address.trim(),
      lat: stop.lat,
      lng: stop.lng,
      defaultNote: stop.note.trim().isNotEmpty
          ? stop.note.trim()
          : (existing.isNotEmpty
              ? (existing.first['default_note'] as String? ?? '')
              : ''),
      deliveryCount: prevCount + 1,
      lastDeliveredAt: DateTime.now(),
    );

    await db.insert(
      'saved_customers',
      record.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSavedCustomer(String phone) async {
    final db = await _dbProvider();
    await db.delete(
      'saved_customers',
      where: 'phone = ?',
      whereArgs: [Formatters.normalizePhone(phone)],
    );
  }

  Future<Map<String, dynamic>> exportBackupJson(RiderSettings settings) async {
    final activeStops = await loadActiveStops();
    final history = await loadHistoryRounds();
    final customers = await loadSavedCustomers();
    return {
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': settings.toJson(),
      'activeStops': activeStops.map((s) => s.toJson()).toList(),
      'history': history.map((r) => r.toJson()).toList(),
      'savedCustomers': customers.map((c) => c.toJson()).toList(),
    };
  }

  Future<RiderSettings?> restoreBackupJson(Map<String, dynamic> data) async {
    final db = await _dbProvider();
    final activeStops = (data['activeStops'] as List? ?? [])
        .map((e) => DeliveryStop.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final history = (data['history'] as List? ?? [])
        .map((e) => DeliveryRound.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final customers = (data['savedCustomers'] as List? ?? [])
        .map((e) => SavedCustomer.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    await db.transaction((txn) async {
      await txn.delete('stops');
      await txn.delete('rounds');
      await txn.delete('saved_customers');
      final batch = txn.batch();

      for (var i = 0; i < activeStops.length; i++) {
        batch.insert(
          'stops',
          activeStops[i].copyWith(roundId: 'active', sortOrder: i).toDbMap(),
        );
      }

      for (final round in history) {
        batch.insert('rounds', round.toDbMap());
        for (var i = 0; i < round.stops.length; i++) {
          batch.insert(
            'stops',
            round.stops[i]
                .copyWith(roundId: round.id, sortOrder: i)
                .toDbMap(),
          );
        }
      }

      for (final customer in customers) {
        batch.insert('saved_customers', customer.toDbMap());
      }

      await batch.commit(noResult: true);
    });

    if (data['settings'] is Map) {
      return RiderSettings.fromJson(
        Map<String, dynamic>.from(data['settings'] as Map),
      );
    }
    return null;
  }
}
