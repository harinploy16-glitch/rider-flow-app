import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();

  static const int _version = 1;
  static const String _dbName = 'rider_flow_v1.db';
  static Database? _instance;

  static Future<Database> instance() async {
    if (_instance != null && _instance!.isOpen) {
      return _instance!;
    }
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, _dbName);
    _instance = await openDatabase(
      dbPath,
      version: _version,
      onCreate: (db, version) async => createSchema(db),
    );
    return _instance!;
  }

  static Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE rounds (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '',
        started_at INTEGER NOT NULL,
        finished_at INTEGER NOT NULL,
        total_distance_km REAL NOT NULL DEFAULT 0,
        fuel_cost REAL NOT NULL DEFAULT 0,
        extra_expense REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE stops (
        id TEXT PRIMARY KEY,
        round_id TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        customer_name TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        lat REAL,
        lng REAL,
        parcel_code TEXT NOT NULL DEFAULT '',
        parcel_count INTEGER NOT NULL DEFAULT 1,
        parcel_tags TEXT NOT NULL DEFAULT '[]',
        cod_amount REAL NOT NULL DEFAULT 0,
        payment_method TEXT NOT NULL DEFAULT 'none',
        cod_collected REAL NOT NULL DEFAULT 0,
        priority TEXT NOT NULL DEFAULT 'normal',
        status TEXT NOT NULL DEFAULT 'pending',
        fail_reason TEXT NOT NULL DEFAULT '',
        photo_path TEXT NOT NULL DEFAULT '',
        signature_path TEXT NOT NULL DEFAULT '',
        eta_minutes INTEGER,
        leg_distance_km REAL,
        zone_index INTEGER NOT NULL DEFAULT 0,
        locked_order INTEGER NOT NULL DEFAULT 0,
        completed_at INTEGER,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_stops_round_order ON stops (round_id, sort_order)',
    );

    await db.execute('''
      CREATE TABLE saved_customers (
        phone TEXT PRIMARY KEY,
        customer_name TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        lat REAL,
        lng REAL,
        default_note TEXT NOT NULL DEFAULT '',
        delivery_count INTEGER NOT NULL DEFAULT 1,
        last_delivered_at INTEGER NOT NULL
      )
    ''');
  }
}
