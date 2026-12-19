# Works Without Signal

Field Visits is a small Flutter app for agents logging shop visits when coverage is unreliable. It has two screens: **Today's visits** and **Log visit**.

## Run it

Install [Flutter 3.50.3 or newer](https://docs.flutter.dev/install/archive) and set up an Android emulator or, on macOS with Xcode, an iOS simulator. Start the device, then from the repository root run:

```sh
flutter run
```

No API keys, server, or store account are needed. The app uses SQLite and a local sync stub that simulates network success and failure. Changing the emulator's network settings does not change the stub.

## Try the offline flow

1. On **Today's visits**, turn on **Simulate no signal**.
2. Tap **Log visit**, enter the shop name and outcome, optionally add a note, then save. The visit appears as **Pending**.
3. Fully stop and relaunch the app (not hot reload). The visit and the simulated offline setting should still be there.
4. Use **Retry now** while offline: the visit remains **Pending**. Turn **Simulate no signal** off: the app retries, and after the stub acknowledges the visit, it shows **Synced**. The app also retries on resume and periodically while in the foreground.

## Checks

```sh
flutter analyze
flutter test
```

The tests use an on-disk SQLite database to check that a visit survives a close/reopen and that failed sync leaves visits pending until retry succeeds. The retry test includes a pending visit from yesterday to check that the queue is not limited to today's screen. The widget test drives the form and checks that the visible status changes from **Pending** to **Synced**.

## Why this design

Saving a visit commits it to SQLite before attempting sync. The same stored row serves as the queue entry: it stays **Pending** until the stub acknowledges it, including after a restart. Only the list is filtered by local date; the retry worker reads all pending rows.

The first production change I'd make is to replace the stub with an idempotent API using a stable client-generated visit ID. If a server accepted a visit but its acknowledgement was lost, a retry should not create a duplicate. The demo does not send anything off the device or run sync while the app is closed.
