import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:works_without_signal/visits.dart';

void main() {
  late Directory directory;
  late String databasePath;
  VisitStore? store;

  Future<VisitStore> openStore() async {
    final opened = await VisitStore.open(
      factory: databaseFactoryFfi,
      path: databasePath,
    );
    store = opened;
    return opened;
  }

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('field_visits_test_');
    databasePath = '${directory.path}/visits.sqlite';
  });

  tearDown(() async {
    await store?.close();
    store = null;
    await directory.delete(recursive: true);
  });

  test(
    'a visit and its pending state survive reopening the database',
    () async {
      final original = await openStore();
      final now = DateTime(2026, 12, 19, 14, 30);
      await original.setOffline(true);
      final id = await original.add(
        shopName: 'Corner Market',
        outcome: 'Follow-up needed',
        note: 'Ask for the owner on Tuesday.',
        createdAt: now,
      );
      await original.close();
      store = null;

      final reopened = await openStore();
      final visit = (await reopened.today(now)).single;
      expect(visit.id, id);
      expect(visit.shopName, 'Corner Market');
      expect(visit.outcome, 'Follow-up needed');
      expect(visit.note, 'Ask for the owner on Tuesday.');
      expect(visit.createdAt.isAtSameMomentAs(now), isTrue);
      expect(visit.synced, isFalse);
      expect((await reopened.pending()).map((visit) => visit.id), [id]);
      expect(await reopened.isOffline(), isTrue);
    },
  );

  test('retry syncs pending visits from today and yesterday', () async {
    final local = await openStore();
    final now = DateTime(2026, 12, 19, 8);
    final yesterday = DateTime(2026, 12, 18, 17);
    final olderId = await local.add(
      shopName: 'Lake Grocers',
      outcome: 'Completed',
      note: 'Met the owner.',
      createdAt: yesterday,
    );
    final todayId = await local.add(
      shopName: 'Corner Market',
      outcome: 'Closed',
      note: '',
      createdAt: now,
    );

    final endpoint = DemoSyncEndpoint(local, latency: Duration.zero);
    final uploadedIds = <int>[];
    var attempts = 0;
    final sync = VisitSync(local, (visit) async {
      attempts++;
      await endpoint.upload(visit);
      uploadedIds.add(visit.id);
    });

    await local.setOffline(true);
    await sync.run();
    expect(attempts, greaterThan(0));
    expect(uploadedIds, isEmpty);
    expect(
      (await local.pending()).map((visit) => visit.id),
      unorderedEquals([olderId, todayId]),
    );
    final visible = (await local.today(now)).single;
    expect(visible.id, todayId);
    expect(visible.synced, isFalse);

    await local.setOffline(false);
    await sync.run();
    expect(uploadedIds, unorderedEquals([olderId, todayId]));
    expect(await local.pending(), isEmpty);
    expect((await local.today(now)).single.synced, isTrue);
    expect((await local.today(yesterday)).single.synced, isTrue);

    await sync.run();
    expect(uploadedIds, hasLength(2));
  });
}
