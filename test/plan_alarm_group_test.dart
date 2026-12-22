import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twince_alarm/models/alarm_item.dart';
import 'package:twince_alarm/models/imported_plan.dart';
import 'package:twince_alarm/screens/home_screen.dart';
import 'package:twince_alarm/services/alarm_bridge.dart';

void main() {
  testWidgets('plan cards expand by ID and edit only the selected alarm', (
    tester,
  ) async {
    final bridge = AlarmBridge.instance;
    bridge.useMemorySession();
    addTearDown(bridge.clearMemorySession);
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    AlarmItem alarm(int id, String name, int hour) => AlarmItem(
      id: id,
      hour: hour,
      minute: 0,
      label: name,
      subtitle: 'Message',
      enabled: false,
      vibrate: true,
      soundUri: '',
      repeatDays: const [1, 3],
    );
    ImportedTask task(int id, String title) => ImportedTask(
      sourceTaskId: 'task-$id',
      title: title,
      description: '',
      hour: id,
      minute: 0,
      repeatDays: const [1, 3],
      enabled: false,
      weekAssignments: const [],
      alarmId: id,
    );
    ImportedPlan plan(String id, List<ImportedTask> tasks) => ImportedPlan(
      sourcePlanId: id,
      title: 'Shared title',
      weekMode: PlanWeekMode.every,
      tasks: tasks,
      sourceFormat: 'twince-plan',
      sourceVersion: 1,
    );
    await bridge.upsert(alarm(1, 'First', 7).copyWith(enabled: true));
    await bridge.upsert(alarm(2, 'Second', 8));
    await bridge.upsert(alarm(3, 'Other plan', 9));
    await bridge.upsert(alarm(4, 'Standalone', 10));
    final planLibrary = encodePlanLibrary([
      plan('plan-a', [task(1, 'First'), task(2, 'Second')]),
      plan('plan-b', [task(3, 'Other plan')]),
    ]);
    await bridge.savePlanLibrary(planLibrary);

    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Shared title'), findsNWidgets(2));
    expect(find.text('Mon Wed · 1 active alarm'), findsOneWidget);
    expect(find.text('Mon Wed · 0 active alarms'), findsOneWidget);
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsNothing);
    expect(find.text('Other plan'), findsNothing);
    expect(find.text('Standalone'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('plan-header-plan-a')));
    await tester.pump();
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Other plan'), findsNothing);
    expect(find.byKey(const ValueKey('alarm-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('alarm-2')), findsOneWidget);

    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    expect(find.text('Edit alarm'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Second',
    );
    await tester.enterText(find.byType(TextField).first, 'Edited second');
    await tester.ensureVisible(find.text('Save alarm'));
    await tester.tap(find.text('Save alarm'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Edited second'), findsOneWidget);
    expect(find.text('Other plan'), findsNothing);
    final saved = await bridge.getAlarms();
    expect(saved, hasLength(4));
    expect(saved.firstWhere((item) => item.id == 1).label, 'First');
    expect(saved.firstWhere((item) => item.id == 2).label, 'Edited second');
    expect(saved.firstWhere((item) => item.id == 3).label, 'Other plan');
    expect(await bridge.loadPlanLibrary(), planLibrary);

    await tester.tap(find.byKey(const ValueKey('plan-header-plan-a')));
    await tester.pump();
    expect(find.text('First'), findsNothing);
    expect(find.text('Edited second'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('plan-header-plan-b')));
    await tester.pump();
    expect(find.text('Other plan'), findsOneWidget);
    expect(find.text('Standalone'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
