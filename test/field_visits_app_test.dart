import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:works_without_signal/main.dart';
import 'package:works_without_signal/visits.dart';

/// FFI uses a real isolate. Let its asynchronous SQLite work and the simulated
/// request complete in real time, while pumping frames to update the widgets.
Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
  final timeout = Stopwatch()..start();
  while (finder.evaluate().isEmpty &&
      timeout.elapsed < const Duration(seconds: 5)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(finder, findsOneWidget);
}

void main() {
  testWidgets('saves a visit offline and renders it synced after retry', (
    tester,
  ) async {
    await tester.runAsync(() async {
      sqfliteFfiInit();
      sqlite.databaseFactory = databaseFactoryFfi;
      final directory = await Directory.systemTemp.createTemp('field_ui_');
      await databaseFactoryFfi.setDatabasesPath(directory.path);
      final store = await VisitStore.open();
      try {
        await tester.binding.setSurfaceSize(const Size(400, 860));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(const FieldVisitsApp());
        final mode = find.byType(SwitchListTile);
        await pumpUntil(tester, mode);
        await tester.tap(mode);
        await pumpUntil(tester, find.text('Demo sync is offline'));

        await tester.tap(find.text('Log visit'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(
          find.byType(TextFormField).first,
          'Corner Market',
        );
        await tester.tap(find.text('Completed'));
        await tester.enterText(
          find.byType(TextFormField).last,
          'Met the owner.',
        );
        final save = find.text('Save visit');
        await tester.ensureVisible(save);
        await tester.tap(save);
        await pumpUntil(tester, find.text('Pending'));
        expect(find.text('Corner Market'), findsOneWidget);
        expect(find.text('Met the owner.'), findsOneWidget);

        final retry = find.widgetWithText(TextButton, 'Retry now');
        await pumpUntil(tester, find.text('1 visit waiting to sync'));
        await tester.tap(retry);
        await pumpUntil(tester, find.text('Syncing visits…'));
        await pumpUntil(tester, find.text('1 visit waiting to sync'));
        expect(find.text('Pending'), findsOneWidget);

        await tester.tap(mode);
        await pumpUntil(tester, find.text('Synced'));
        expect(find.text('Pending'), findsNothing);
        expect(find.text('No visits waiting to sync'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.binding.setSurfaceSize(null);
        await store.close();
        await directory.delete(recursive: true);
      }
    });
  });
}
