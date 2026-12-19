import 'package:sqflite/sqflite.dart';

class Visit {
  const Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required this.createdAt,
    required this.synced,
  });

  final int id;
  final String shopName;
  final String outcome;
  final String note;
  final DateTime createdAt;
  final bool synced;

  factory Visit.fromRow(Map<String, Object?> row) => Visit(
    id: row['id'] as int,
    shopName: row['shop_name'] as String,
    outcome: row['outcome'] as String,
    note: row['note'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    synced: row['synced'] == 1,
  );
}

class VisitStore {
  VisitStore._(this._db);

  final Database _db;

  static Future<VisitStore> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath =
        path ?? '${await dbFactory.getDatabasesPath()}/field_visits.db';
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE visits (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              shop_name TEXT NOT NULL,
              outcome TEXT NOT NULL,
              note TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              synced INTEGER NOT NULL DEFAULT 0 CHECK (synced IN (0, 1))
            )
          ''');
          await db.execute('''
            CREATE TABLE demo_settings (
              id INTEGER PRIMARY KEY CHECK (id = 1),
              offline INTEGER NOT NULL CHECK (offline IN (0, 1))
            )
          ''');
        },
      ),
    );
    return VisitStore._(db);
  }

  Future<int> add({
    required String shopName,
    required String outcome,
    required String note,
    required DateTime createdAt,
  }) => _db.insert('visits', {
    'shop_name': shopName,
    'outcome': outcome,
    'note': note,
    'created_at': createdAt.millisecondsSinceEpoch,
  });

  Future<List<Visit>> today(DateTime now) async {
    final local = now.toLocal();
    final start = DateTime(local.year, local.month, local.day);
    final end = DateTime(local.year, local.month, local.day + 1);
    final rows = await _db.query(
      'visits',
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(Visit.fromRow).toList(growable: false);
  }

  Future<List<Visit>> pending() async {
    // The list is scoped to today; the durable sync queue is not.
    final rows = await _db.query(
      'visits',
      where: 'synced = 0',
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(Visit.fromRow).toList(growable: false);
  }

  Future<void> markSynced(int id) async {
    await _db.update('visits', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
  }

  Future<bool> isOffline() async {
    final rows = await _db.query(
      'demo_settings',
      columns: ['offline'],
      where: 'id = 1',
    );
    return rows.isNotEmpty && rows.single['offline'] == 1;
  }

  Future<void> setOffline(bool offline) async {
    await _db.insert('demo_settings', {
      'id': 1,
      'offline': offline ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> close() => _db.close();
}

class TemporarySyncException implements Exception {
  const TemporarySyncException();
}

/// A local stand-in for an endpoint. Successful return means acknowledged.
class DemoSyncEndpoint {
  DemoSyncEndpoint(
    this.store, {
    this.latency = const Duration(milliseconds: 250),
  });

  final VisitStore store;
  final Duration latency;

  Future<void> upload(Visit visit) async {
    await Future<void>.delayed(latency);
    if (await store.isOffline()) {
      throw const TemporarySyncException();
    }
  }
}

class VisitSync {
  VisitSync(this._store, this._upload);

  final VisitStore _store;
  final Future<void> Function(Visit) _upload;
  Future<void>? _inFlight;

  Future<void> run() => _inFlight ??= _drain().whenComplete(() {
    _inFlight = null;
  });

  Future<void> _drain() async {
    for (final visit in await _store.pending()) {
      try {
        await _upload(visit);
      } on TemporarySyncException {
        // The local queue remains intact for the next retry.
        return;
      }
      await _store.markSynced(visit.id);
    }
  }
}
