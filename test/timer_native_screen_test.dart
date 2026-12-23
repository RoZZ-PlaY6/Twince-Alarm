import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twince_alarm/screens/timer_screen.dart';

const channel = MethodChannel('com.twince.alarm/alarms');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> state;
  late List<String> calls;
  late List<Map<String, dynamic>> scheduled;
  late bool exactAlarmAllowed;
  late bool notificationsAllowed;

  setUp(() {
    TimerScreen.nativeTimerForTesting = true;
    state = {
      'status': 'idle',
      'selectedMs': 0,
      'remainingMs': 0,
      'soundUri': '',
      'soundName': 'Default alarm',
    };
    calls = [];
    scheduled = [];
    exactAlarmAllowed = true;
    notificationsAllowed = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'permissions':
              return {
                'notifications': notificationsAllowed,
                'exactAlarm': exactAlarmAllowed,
                'fullScreenIntent': true,
              };
            case 'startTimer':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              scheduled.add(args);
              state = {
                'status': 'running',
                'selectedMs': args['durationMs'],
                'remainingMs': args['durationMs'],
                'soundUri': args['soundUri'],
                'soundName': args['soundName'],
                'soundEnabled': true,
              };
            case 'pauseTimer':
              state['status'] = 'paused';
              state['remainingMs'] = 123000;
            case 'resumeTimer':
              state['status'] = 'running';
            case 'resetTimer':
              state['status'] = 'idle';
              state['remainingMs'] = 0;
          }
          return Map<String, dynamic>.from(state);
        });
  });

  tearDown(() {
    TimerScreen.nativeTimerForTesting = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('start, pause, resume and reset reach the native timer', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: TimerScreen()));
    await tester.pump();
    await tester.tap(find.text('00:10:00'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump();
    expect(scheduled.single['durationMs'], 600000);
    expect(find.text('Pause'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(find.text('00:02:03'), findsOneWidget);
    await tester.tap(find.text('Resume'));
    await tester.pump();
    expect(calls.where((call) => call == 'resumeTimer'), hasLength(1));
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(calls.where((call) => call == 'resetTimer'), hasLength(1));
    expect(find.text('Start'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('returning after native expiry does not replay or reschedule', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: TimerScreen()));
    await tester.pump();
    await tester.tap(find.text('00:10:00'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump();
    state['status'] = 'finished';
    state['remainingMs'] = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls.where((call) => call == 'startTimer'), hasLength(1));
    expect(calls, isNot(contains('previewSound')));
    expect(find.text('Time is up'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('missing exact alarm access explains why timer cannot start', (
    tester,
  ) async {
    exactAlarmAllowed = false;
    await tester.pumpWidget(const MaterialApp(home: TimerScreen()));
    await tester.pump();
    await tester.tap(find.text('00:10:00'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(scheduled, isEmpty);
    expect(find.textContaining('Allow exact alarms'), findsOneWidget);
  });

  testWidgets('missing notification access warns when starting', (
    tester,
  ) async {
    notificationsAllowed = false;
    await tester.pumpWidget(const MaterialApp(home: TimerScreen()));
    await tester.pump();
    await tester.tap(find.text('00:10:00'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(scheduled, hasLength(1));
    expect(
      find.textContaining('Enable Twince Alarm notifications'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
