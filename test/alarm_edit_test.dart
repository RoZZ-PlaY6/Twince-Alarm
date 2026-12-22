import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twince_alarm/models/alarm_item.dart';
import 'package:twince_alarm/screens/edit_alarm_screen.dart';
import 'package:twince_alarm/screens/home_screen.dart';
import 'package:twince_alarm/services/alarm_bridge.dart';

const channel = MethodChannel('com.twince.alarm/alarms');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('editing and cancelling preserve the existing alarm', (
    tester,
  ) async {
    var stored = <String, Object?>{
      'id': 7,
      'hour': 8,
      'minute': 15,
      'label': 'School',
      'subtitle': 'Bring books',
      'enabled': false,
      'vibrate': false,
      'soundUri': 'content://chime',
      'repeatDays': [1, 3],
      'weekTags': ['Z'],
    };
    var saves = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getAlarms':
              return [stored];
            case 'upsertAlarm':
              saves++;
              stored = Map<String, Object?>.from(call.arguments as Map);
              return stored;
            case 'listAlarmSounds':
              return [
                {'name': 'Default alarm', 'uri': ''},
                {'name': 'Chime', 'uri': 'content://chime'},
                {'name': 'Bell', 'uri': 'content://bell'},
              ];
            default:
              return null;
          }
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> openEditor() async {
      final alarm = (await AlarmBridge.instance.getAlarms()).single;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => EditAlarmScreen(alarm: alarm),
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    await openEditor();
    await tester.enterText(find.byType(TextField).first, 'New name');
    await tester.tap(find.text('Sound'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bell'));
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save alarm'));
    await tester.tap(find.text('Save alarm'));
    await tester.pumpAndSettle();

    expect(saves, 1);
    var reloaded = (await AlarmBridge.instance.getAlarms()).single;
    expect(reloaded.id, 7);
    expect(reloaded.label, 'New name');
    expect(reloaded.soundUri, 'content://bell');
    expect(reloaded.subtitle, 'Bring books');
    expect(reloaded.enabled, isFalse);
    expect(reloaded.vibrate, isFalse);
    expect(reloaded.repeatDays, [1, 3]);
    expect(reloaded.weekTags, ['Z']);

    await tester.pumpWidget(const SizedBox.shrink());
    await openEditor();
    expect(find.text('New name'), findsOneWidget);
    expect(find.text('Bell'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Only name');
    await tester.ensureVisible(find.text('Save alarm'));
    await tester.tap(find.text('Save alarm'));
    await tester.pumpAndSettle();
    reloaded = (await AlarmBridge.instance.getAlarms()).single;
    expect(reloaded.label, 'Only name');
    expect(reloaded.soundUri, 'content://bell');
    expect(saves, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await openEditor();
    await tester.enterText(find.byType(TextField).first, 'Cancelled');
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect((await AlarmBridge.instance.getAlarms()).single.label, 'Only name');
    expect(saves, 2);
  });

  testWidgets('a late sound list does not reset a selection', (tester) async {
    final sounds = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'listAlarmSounds') return sounds.future;
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const alarm = AlarmItem(
      id: 7,
      hour: 8,
      minute: 15,
      label: 'School',
      subtitle: 'Message',
      enabled: true,
      vibrate: true,
      soundUri: 'content://chime',
      repeatDays: [],
    );
    await tester.pumpWidget(
      const MaterialApp(home: EditAlarmScreen(alarm: alarm)),
    );
    await tester.pump();
    await tester.tap(find.text('Sound'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default alarm').last);
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    sounds.complete([
      {'name': 'Default alarm', 'uri': ''},
      {'name': 'Chime', 'uri': 'content://chime'},
    ]);
    await tester.pump();
    expect(find.text('Default alarm'), findsOneWidget);
    expect(find.text('Chime'), findsNothing);
  });

  testWidgets('save waits for native failure and keeps the editor open', (
    tester,
  ) async {
    final result = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'upsertAlarm') return result.future;
          if (call.method == 'listAlarmSounds') return <Object>[];
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const alarm = AlarmItem(
      id: 7,
      hour: 8,
      minute: 15,
      label: 'School',
      subtitle: 'Message',
      enabled: true,
      vibrate: true,
      soundUri: '',
      repeatDays: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const EditAlarmScreen(alarm: alarm),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Changed');
    await tester.ensureVisible(find.text('Save alarm'));
    await tester.tap(find.text('Save alarm'));
    await tester.pump();
    expect(find.text('Edit alarm'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    result.completeError(
      PlatformException(
        code: 'native_error',
        message: 'Could not save the alarm to storage',
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Edit alarm'), findsOneWidget);
    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('Could not save the alarm to storage'), findsOneWidget);
    expect(find.text('Save alarm'), findsOneWidget);
  });

  testWidgets('a late older reload cannot replace the latest alarm list', (
    tester,
  ) async {
    final oldReload = Completer<Object?>();
    final newReload = Completer<Object?>();
    var reads = 0;
    Map<String, Object> alarm(String label) => {
      'id': 7,
      'hour': 8,
      'minute': 15,
      'label': label,
      'subtitle': 'Message',
      'enabled': true,
      'vibrate': true,
      'soundUri': '',
      'repeatDays': <int>[],
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getAlarms') {
            reads++;
            if (reads == 2) return oldReload.future;
            if (reads == 3) return newReload.future;
            return [alarm('Original')];
          }
          if (call.method == 'permissions') {
            return {
              'notifications': true,
              'exactAlarm': true,
              'fullScreenIntent': true,
            };
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(reads, 3);
    newReload.complete([alarm('Updated')]);
    await tester.pump();
    await tester.pump();
    oldReload.complete([alarm('Original')]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Updated'), findsWidgets);
    expect(find.text('Original'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
