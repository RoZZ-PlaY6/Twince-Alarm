import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twince_alarm/models/alarm_item.dart';
import 'package:twince_alarm/models/imported_plan.dart';
import 'package:twince_alarm/screens/home_screen.dart';
import 'package:twince_alarm/services/alarm_bridge.dart';
import 'package:twince_alarm/services/backup_service.dart';
import 'package:twince_alarm/services/plan_repository.dart';

void main() {
  final bridge = AlarmBridge.instance;

  Future<void> setup(
    WidgetTester tester, {
    Size size = const Size(900, 1800),
  }) async {
    bridge.useMemorySession();
    addTearDown(bridge.clearMemorySession);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AlarmItem alarm(int id, String name, bool enabled, String sound) =>
        AlarmItem(
          id: id,
          hour: id + 6,
          minute: 15,
          label: name,
          subtitle: 'Message $id',
          enabled: enabled,
          vibrate: id.isEven,
          soundUri: sound,
          repeatDays: id.isEven ? const [2, 4] : const [1, 3],
          weekTags: const ['Z'],
        );
    ImportedTask task(int id) => ImportedTask(
      sourceTaskId: 'task-$id',
      title: 'Task $id',
      description: 'Details',
      hour: id + 6,
      minute: 15,
      repeatDays: const [1, 3],
      enabled: true,
      weekAssignments: const [PlanWeek.z],
      alarmId: id,
    );
    ImportedPlan plan(String id, List<ImportedTask> tasks) => ImportedPlan(
      sourcePlanId: id,
      title: 'Same title',
      weekMode: PlanWeekMode.evenOdd,
      tasks: tasks,
      sourceFormat: 'twince-plan',
      sourceVersion: 1,
    );
    await bridge.upsert(alarm(1, 'First', true, 'content://first'));
    await bridge.upsert(alarm(2, 'Second', false, 'content://second'));
    await bridge.upsert(alarm(3, 'Other', true, 'content://other'));
    await bridge.upsert(alarm(4, 'Standalone', true, ''));
    await bridge.savePlanLibrary(
      encodePlanLibrary([
        plan('a', [task(1), task(2)]),
        plan('b', [task(3)]),
      ]),
    );
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
    await tester.pump();
  }

  Finder withinPlan(String id, Finder child) =>
      find.descendant(of: find.byKey(ValueKey('plan-$id')), matching: child);

  testWidgets('edit icon and label share a button on a narrow screen', (
    tester,
  ) async {
    await setup(tester, size: const Size(320, 900));
    final header = find.byKey(const ValueKey('plan-header-a'));
    final icon = withinPlan('a', find.byIcon(Icons.edit_outlined));
    final label = withinPlan('a', find.text('Edit all'));
    final menu = withinPlan('a', find.byTooltip('Plan options'));
    final chevron = withinPlan('a', find.byIcon(Icons.expand_more));
    final button = find
        .ancestor(of: label, matching: find.byType(TextButton))
        .first;
    expect(find.descendant(of: button, matching: icon), findsOneWidget);
    expect(tester.getRect(icon).right, lessThan(tester.getRect(label).left));
    expect(tester.getCenter(icon).dy, closeTo(tester.getCenter(label).dy, 1));
    expect(
      tester.getRect(button).right,
      lessThanOrEqualTo(tester.getRect(menu).left),
    );
    expect(
      tester.getRect(menu).right,
      lessThanOrEqualTo(tester.getRect(chevron).left),
    );
    expect(
      tester.getRect(chevron).right,
      lessThanOrEqualTo(tester.getRect(header).right),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(icon);
      tester.view.physicalSize = const Size(900, 1800);
    await tester.pumpAndSettle();
    expect(find.text('Edit all · Same title'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(withinPlan('a', find.byIcon(Icons.expand_more)), findsOneWidget);
    expect(find.byKey(const ValueKey('alarm-1')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'bulk sound change preserves other fields and cancel saves nothing',
    (tester) async {
      await setup(tester);
      final before = await bridge.getAlarms();
      await tester.tap(withinPlan('a', find.text('Edit all')));
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(find.text('Mixed / Leave unchanged'), findsWidgets);
      await tester.tap(find.text('Sound'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Default alarm'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        (await bridge.getAlarms()).map((item) => item.toMap()).toList(),
        before.map((item) => item.toMap()).toList(),
      );
      expect(find.byKey(const ValueKey('alarm-1')), findsNothing);

      await tester.tap(withinPlan('a', find.text('Edit all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sound'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Default alarm'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      var after = await bridge.getAlarms();
      for (final original in before) {
        final actual = after.singleWhere((item) => item.id == original.id);
        expect(
          actual.toMap(),
          original.copyWith(soundUri: original.id <= 2 ? '' : null).toMap(),
        );
      }
      final repository = PlanRepository();
      await repository.load();
      await repository.reconcile(DateTime.now());
      after = await bridge.getAlarms();
      expect(after.singleWhere((item) => item.id == 1).soundUri, '');
      expect(after.singleWhere((item) => item.id == 2).repeatDays, [2, 4]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'delete confirmation removes only target alarms and preserves tasks',
    (tester) async {
      await setup(tester);
      final originalPlan = decodePlanLibraryDocument(
        await bridge.loadPlanLibrary(),
      ).plans.first;
      Future<void> menu() async {
        await tester.tap(withinPlan('a', find.byTooltip('Plan options')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete all').last);
        await tester.pumpAndSettle();
      }

      await menu();
      expect(
        find.text(
          'Delete 2 alarms from Same title? The plan and its tasks will remain.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await bridge.getAlarms(), hasLength(4));
      expect(find.byKey(const ValueKey('alarm-1')), findsNothing);

      await menu();
      await tester.tap(find.text('Delete all').last);
      await tester.pumpAndSettle();
      expect((await bridge.getAlarms()).map((item) => item.id), [3, 4]);
      expect(find.byKey(const ValueKey('plan-a')), findsNothing);
      expect(find.byKey(const ValueKey('plan-b')), findsOneWidget);
      final document = decodePlanLibraryDocument(
        await bridge.loadPlanLibrary(),
      );
      final retained = document.plans.firstWhere(
        (plan) => plan.sourcePlanId == 'a',
      );
      expect(retained.tasks.map((task) => task.alarmId), [-1, -1]);
      expect(
        retained.tasks.map((task) => task.toJson()),
        originalPlan.tasks.map((task) => task.copyWith(alarmId: -1).toJson()),
      );
      final repository = PlanRepository();
      await repository.load();
      await repository.reconcile(DateTime.now());
      expect((await bridge.getAlarms()).map((item) => item.id), [3, 4]);
      final backup = BackupService.validate(
        await BackupService(bridge: bridge).create(),
      );
      expect(
        (jsonDecode(jsonEncode(backup))['planLibrary']['plans'] as List),
        hasLength(2),
      );
      final imported = jsonEncode({
        'format': 'twince-plan',
        'version': 1,
        'source': 'twince',
        'exportedAt': '2026-10-25T08:00:00.000Z',
        'timezone': '+03:30',
        'plan': {
          'id': 'a',
          'title': 'Same title',
          'weekMode': 'even_odd',
          'weekReference': {'evenLabel': 'Z', 'oddLabel': 'F'},
          'tasks': [
            for (final id in [1, 2])
              {
                'id': 'task-$id',
                'title': 'Task $id',
                'description': 'Details',
                'startTime': '06:00',
                'startSecond': 21600,
                'endTime': '07:00',
                'days': ['mon'],
                'enabled': true,
                'weekType': 'even',
                'weekLabel': 'Z',
              },
          ],
        },
      });
      await repository.commit(repository.preview(imported));
      expect((await bridge.getAlarms()), hasLength(4));
      expect(
        repository.plans
            .firstWhere((plan) => plan.sourcePlanId == 'a')
            .tasks
            .every((task) => task.alarmId > 0),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
